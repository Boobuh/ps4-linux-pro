// SPDX-License-Identifier: GPL-2.0
/*
 * PS4 MN864729 HDMI-CEC adapter (Baikal / Belize) via ICC I2C.
 *
 * Bus: Linux adapter name "icc" (drivers/ps4/icc/i2c.c) → apcie_icc_cmd(0x10,…).
 * Addr: 7-bit 0x3D (f0f Belize used 8-bit 0x7A). Proven ACK on live Arch 2026-12-18.
 *
 * RX map (fail0verflow Aux Hax 4):
 *   0x61 RX FIFO byte   0x62 total remaining   0x63 this-msg len   0x69 err
 * These read RO on hardware (empty → 0).
 *
 * TX map is not public; writable window on 0x3D is 0x50–0x5F (+ 0x80/0x8d/0x8f).
 * Defaults treat 0x50 as data base, 0x59 as length, 0x8F as kick — override with
 * module params after sniffing. Optimistic TX status until we confirm line ACKs.
 */
#include <linux/module.h>
#include <linux/i2c.h>
#include <linux/slab.h>
#include <linux/delay.h>
#include <linux/bitops.h>
#include <linux/string.h>
#include <linux/workqueue.h>
#include <media/cec.h>

#define DRV_NAME		"ps4_cec"

#define PS4_CEC_I2C_ADDR	0x3D
#define PS4_CEC_REG_RX_FIFO	0x61
#define PS4_CEC_REG_RX_TOTAL	0x62
#define PS4_CEC_REG_RX_LEN	0x63
#define PS4_CEC_REG_RX_ERR	0x69
#define PS4_CEC_TX_MAX		16

static int i2c_addr = PS4_CEC_I2C_ADDR;
module_param(i2c_addr, int, 0644);
MODULE_PARM_DESC(i2c_addr, "7-bit I2C address on icc (default 0x3d)");

static int tx_data_base = 0x50;
module_param(tx_data_base, int, 0644);
MODULE_PARM_DESC(tx_data_base, "first TX data register (default 0x50)");

static int tx_len_reg = 0x59;
module_param(tx_len_reg, int, 0644);
MODULE_PARM_DESC(tx_len_reg, "TX length register (default 0x59)");

static int tx_kick_reg = 0x8f;
module_param(tx_kick_reg, int, 0644);
MODULE_PARM_DESC(tx_kick_reg, "TX kick/control register (default 0x8f)");

static int tx_kick_bit = 0;
module_param(tx_kick_bit, int, 0644);
MODULE_PARM_DESC(tx_kick_bit, "bit to set in kick reg to start TX (default 0)");

static int poll_ms = 50;
module_param(poll_ms, int, 0644);
MODULE_PARM_DESC(poll_ms, "RX poll interval ms (default 50)");

static int tx_optimistic = 1;
module_param(tx_optimistic, int, 0644);
MODULE_PARM_DESC(tx_optimistic, "report TX OK without line ACK proof (default 1)");

/*
 * NEVER-AGAIN 2026-12-18: writing the heuristic kick reg (0x8f) via ICC wedged
 * the live console (SSH dead, power-hold). Default OFF — soft-NACK TX until the
 * map is proven with tx_hw=1 on a disposable session.
 */
static int tx_hw = 0;
module_param(tx_hw, int, 0644);
MODULE_PARM_DESC(tx_hw, "1=touch MN864729 TX regs; 0=soft-NACK only (default 0)");

struct ps4_cec_priv {
	struct i2c_client *client;
	struct cec_adapter *adap;
	struct delayed_work rx_work;
	bool enabled;
	u8 log_addr;
};

static struct i2c_client *ps4_cec_auto_client;

static int ps4_cec_rd(struct i2c_client *client, u8 reg)
{
	return i2c_smbus_read_byte_data(client, reg);
}

static int ps4_cec_wr(struct i2c_client *client, u8 reg, u8 val)
{
	return i2c_smbus_write_byte_data(client, reg, val);
}

static int ps4_cec_kick_tx(struct i2c_client *client)
{
	int kick;
	int ret;

	kick = ps4_cec_rd(client, (u8)tx_kick_reg);
	if (kick < 0)
		kick = 0;
	ret = ps4_cec_wr(client, (u8)tx_kick_reg,
			 (u8)(kick | BIT(tx_kick_bit)));
	return ret;
}

static int ps4_cec_push_msg(struct i2c_client *client, const struct cec_msg *msg)
{
	int i;
	int ret;

	for (i = 0; i < msg->len; i++) {
		ret = ps4_cec_wr(client, (u8)(tx_data_base + i), msg->msg[i]);
		if (ret < 0)
			return ret;
	}
	return ps4_cec_wr(client, (u8)tx_len_reg, msg->len);
}

static void ps4_cec_rx_poll(struct work_struct *work)
{
	struct delayed_work *dwork = to_delayed_work(work);
	struct ps4_cec_priv *priv =
		container_of(dwork, struct ps4_cec_priv, rx_work);
	struct i2c_client *client = priv->client;
	struct cec_msg msg;
	int total;
	int len;
	int i;
	int v;

	if (!priv->enabled)
		goto rearm;

	total = ps4_cec_rd(client, PS4_CEC_REG_RX_TOTAL);
	if (total <= 0)
		goto rearm;

	while (total > 0) {
		len = ps4_cec_rd(client, PS4_CEC_REG_RX_LEN);
		if (len <= 0 || len > CEC_MAX_MSG_SIZE)
			break;

		memset(&msg, 0, sizeof(msg));
		msg.len = (u8)len;
		for (i = 0; i < len; i++) {
			v = ps4_cec_rd(client, PS4_CEC_REG_RX_FIFO);
			if (v < 0) {
				dev_warn_ratelimited(&client->dev,
						     "RX FIFO err %d\n", v);
				goto rearm;
			}
			msg.msg[i] = (u8)v;
		}
		cec_received_msg(priv->adap, &msg);
		total = ps4_cec_rd(client, PS4_CEC_REG_RX_TOTAL);
	}

rearm:
	if (priv->enabled)
		schedule_delayed_work(&priv->rx_work,
				      msecs_to_jiffies(max(poll_ms, 10)));
}

static int ps4_cec_adap_enable(struct cec_adapter *adap, bool enable)
{
	struct ps4_cec_priv *priv = cec_get_drvdata(adap);

	priv->enabled = enable;
	if (enable) {
		/* Do not poke kick_reg here — that path wedged ICC (2026-12-18). */
		schedule_delayed_work(&priv->rx_work,
				      msecs_to_jiffies(max(poll_ms, 10)));
	} else {
		cancel_delayed_work_sync(&priv->rx_work);
	}
	return 0;
}

static int ps4_cec_adap_log_addr(struct cec_adapter *adap, u8 logical_addr)
{
	struct ps4_cec_priv *priv = cec_get_drvdata(adap);

	priv->log_addr = logical_addr;
	dev_dbg(&priv->client->dev, "log_addr=%u\n", logical_addr);
	return 0;
}

static int ps4_cec_adap_transmit(struct cec_adapter *adap, u8 attempts,
				 u32 signal_free_time, struct cec_msg *msg)
{
	struct ps4_cec_priv *priv = cec_get_drvdata(adap);
	struct i2c_client *client = priv->client;
	unsigned int tries;
	unsigned int wait_us;
	int attempt;
	int ret;

	if (!msg || msg->len == 0 || msg->len > PS4_CEC_TX_MAX) {
		cec_transmit_attempt_done(adap, CEC_TX_STATUS_ERROR);
		return 0;
	}

	/* Always finish the attempt — never leave cec-ctl blocked. */
	if (!tx_hw) {
		cec_transmit_attempt_done(adap, CEC_TX_STATUS_NACK);
		return 0;
	}

	tries = attempts ? attempts : 1;
	/* Cap wait hard — long sleeps + ICC = wedge risk. */
	wait_us = signal_free_time ? signal_free_time * 2400U : 1000U;
	if (wait_us > 3000U)
		wait_us = 3000U;

	for (attempt = 0; attempt < (int)tries; attempt++) {
		ret = ps4_cec_push_msg(client, msg);
		if (ret < 0) {
			cec_transmit_attempt_done(adap, CEC_TX_STATUS_ERROR);
			return 0;
		}
		ret = ps4_cec_kick_tx(client);
		if (ret < 0) {
			cec_transmit_attempt_done(adap, CEC_TX_STATUS_ERROR);
			return 0;
		}
		usleep_range(wait_us, wait_us + 500U);
		if (tx_optimistic) {
			cec_transmit_attempt_done(adap, CEC_TX_STATUS_OK);
			return 0;
		}
	}

	cec_transmit_attempt_done(adap, CEC_TX_STATUS_NACK);
	return 0;
}

static const struct cec_adap_ops ps4_cec_adap_ops = {
	.adap_enable = ps4_cec_adap_enable,
	.adap_log_addr = ps4_cec_adap_log_addr,
	.adap_transmit = ps4_cec_adap_transmit,
};

static int ps4_cec_probe(struct i2c_client *client,
			 const struct i2c_device_id *id)
{
	struct ps4_cec_priv *priv;
	int total;
	int len;
	int peek;
	int err;
	int ret;
	u32 caps;

	priv = devm_kzalloc(&client->dev, sizeof(*priv), GFP_KERNEL);
	if (!priv)
		return -ENOMEM;

	priv->client = client;
	priv->log_addr = CEC_LOG_ADDR_INVALID;
	i2c_set_clientdata(client, priv);
	INIT_DELAYED_WORK(&priv->rx_work, ps4_cec_rx_poll);

	total = ps4_cec_rd(client, PS4_CEC_REG_RX_TOTAL);
	len = ps4_cec_rd(client, PS4_CEC_REG_RX_LEN);
	peek = ps4_cec_rd(client, PS4_CEC_REG_RX_FIFO);
	err = ps4_cec_rd(client, PS4_CEC_REG_RX_ERR);
	dev_info(&client->dev,
		 "MN864729 CEC id=%s @0x%02x RX total=%d len=%d fifo=%d err=%d; TX base=0x%02x len=0x%02x kick=0x%02x\n",
		 id ? id->name : DRV_NAME, client->addr, total, len, peek, err,
		 tx_data_base, tx_len_reg, tx_kick_reg);

	caps = CEC_CAP_DEFAULTS;
#ifdef CEC_CAP_PHYS_ADDR
	caps |= CEC_CAP_PHYS_ADDR;
#endif
	priv->adap = cec_allocate_adapter(&ps4_cec_adap_ops, priv, DRV_NAME,
					  caps, 1 /* playback LA */);
	if (IS_ERR(priv->adap))
		return PTR_ERR(priv->adap);

	ret = cec_register_adapter(priv->adap, &client->dev);
	if (ret) {
		cec_delete_adapter(priv->adap);
		return ret;
	}

	dev_info(&client->dev, "registered CEC adapter (poll %dms)\n", poll_ms);
	return 0;
}

static int ps4_cec_remove(struct i2c_client *client)
{
	struct ps4_cec_priv *priv = i2c_get_clientdata(client);

	priv->enabled = false;
	cancel_delayed_work_sync(&priv->rx_work);
	cec_unregister_adapter(priv->adap);
	return 0;
}

static const struct i2c_device_id ps4_cec_id[] = {
	{ DRV_NAME, 0 },
	{ }
};
MODULE_DEVICE_TABLE(i2c, ps4_cec_id);

static struct i2c_driver ps4_cec_driver = {
	.driver = {
		.name = DRV_NAME,
	},
	.probe = ps4_cec_probe,
	.remove = ps4_cec_remove,
	.id_table = ps4_cec_id,
};

static struct i2c_adapter *ps4_cec_find_icc(void)
{
	struct i2c_adapter *adap;
	int nr;

	for (nr = 0; nr < 16; nr++) {
		adap = i2c_get_adapter(nr);
		if (!adap)
			continue;
		if (!strcmp(adap->name, "icc"))
			return adap; /* caller puts */
		i2c_put_adapter(adap);
	}
	return NULL;
}

static int __init ps4_cec_init(void)
{
	struct i2c_adapter *adap;
	struct i2c_board_info info = {
		I2C_BOARD_INFO(DRV_NAME, PS4_CEC_I2C_ADDR),
	};
	int ret;

	info.addr = i2c_addr & 0x7f;

	ret = i2c_add_driver(&ps4_cec_driver);
	if (ret)
		return ret;

	adap = ps4_cec_find_icc();
	if (!adap) {
		pr_warn(DRV_NAME ": no i2c adapter named \"icc\" — bind later via new_device\n");
		return 0;
	}

	ps4_cec_auto_client = i2c_new_device(adap, &info);
	i2c_put_adapter(adap);
	if (!ps4_cec_auto_client)
		pr_warn(DRV_NAME ": i2c_new_device(0x%02x) failed\n", info.addr);
	else
		pr_info(DRV_NAME ": bound to icc 0x%02x\n", info.addr);

	return 0;
}
module_init(ps4_cec_init);

static void __exit ps4_cec_exit(void)
{
	if (ps4_cec_auto_client)
		i2c_unregister_device(ps4_cec_auto_client);
	i2c_del_driver(&ps4_cec_driver);
}
module_exit(ps4_cec_exit);

MODULE_DESCRIPTION("PS4 MN864729 HDMI CEC over ICC I2C");
MODULE_AUTHOR("ps4-linux-pro");
MODULE_LICENSE("GPL");
