// SPDX-License-Identifier: GPL-2.0
/*
 * PS4 MN864729 HDMI-CEC adapter (Baikal / Belize) via ICC I2C.
 *
 * How Orbis does it (fail0verflow Aux Hax 4 + psdevwiki EMC UART):
 *   Orbis APU enables “HDMI Device Link” → EMC firmware `cec_task` owns CEC.
 *   EMC talks to MN864729 over I2C slave 0x7A (7-bit 0x3D):
 *     RX page regs: 0x61 FIFO, 0x62 total, 0x63 len, 0x69 err
 *     IRQ page 0x10 (status/mask 0xf2/0xf4/0xf7/…)
 *   EMC UART also exposes `cec` / `hdmir` / `hdmiw` / `hdmis` — APU never
 *   bit-bangs the CEC line itself.
 *
 * How Linux does it:
 *   Same silicon, but EMC’s Orbis CEC task is not running. We reach the
 *   bridge via ICC major 0x10 SMBus (drivers/ps4/icc/i2c.c → 8-bit @0x3d).
 *   That path shares one ICC mutex with a ~15s wait_event timeout. A bad
 *   write that stalls EMC’s I2C engine wedges every ICC user into D-state
 *   (NEVER-AGAIN 2026-12-18: heuristic kick 0x8f + tx_hw=1).
 *
 * CQ 16-bit (ps4_bridge /dev/icc) is a *different* view: IRQ page 0x10
 * matches f0f, but CQ page 0x80 is NOT the SMBus CEC map (2026-12-18 RO).
 * Keep TX on SMBus until a proven match; never CQ page-scan live.
 *
 * TX map is still not public. Defaults:
 *   tx_mode=0 soft-NACK (safe) — never touch TX regs
 *   tx_mode=1 fill buffer+len only (no kick) — for map discovery
 *   tx_mode=2 fill + kick — only after a proven kick reg
 */
#include <linux/module.h>
#include <linux/i2c.h>
#include <linux/slab.h>
#include <linux/delay.h>
#include <linux/bitops.h>
#include <linux/string.h>
#include <linux/workqueue.h>
#include <linux/mutex.h>
#include <linux/atomic.h>
#include <media/cec.h>

#define DRV_NAME		"ps4_cec"

#define PS4_CEC_I2C_ADDR	0x3D
#define PS4_CEC_REG_RX_FIFO	0x61
#define PS4_CEC_REG_RX_TOTAL	0x62
#define PS4_CEC_REG_RX_LEN	0x63
#define PS4_CEC_REG_RX_ERR	0x69
#define PS4_CEC_TX_MAX		16

enum {
	PS4_CEC_TX_SOFT = 0,	/* soft-NACK, no I2C TX writes */
	PS4_CEC_TX_FILL = 1,	/* write data+len only (no kick) */
	PS4_CEC_TX_KICK = 2,	/* fill + kick — dangerous until map proven */
};

static int i2c_addr = PS4_CEC_I2C_ADDR;
module_param(i2c_addr, int, 0644);
MODULE_PARM_DESC(i2c_addr, "7-bit I2C address on icc (default 0x3d)");

static int tx_data_base = 0x50;
module_param(tx_data_base, int, 0644);
MODULE_PARM_DESC(tx_data_base, "first TX data register (default 0x50, heuristic)");

static int tx_len_reg = 0x59;
module_param(tx_len_reg, int, 0644);
MODULE_PARM_DESC(tx_len_reg, "TX length register (default 0x59, heuristic)");

/*
 * Fill-only variants (tx_mode=1) from docs/PS4-CEC-TX-GUESS-MAP.md — no kick.
 *   0 = write plain len to tx_len_reg (default)
 *   1 = H5: write (len | 0x80) to tx_len_reg (some bridges encode "go" in len)
 *   2 = H6: after plain len, write tx_aux_reg = tx_aux_val (default 0x5a=1)
 * NEVER use with tx_mode=2 until Orbis UART proves a kick sequence.
 */
static int tx_fill_variant = 0;
module_param(tx_fill_variant, int, 0644);
MODULE_PARM_DESC(tx_fill_variant, "fill-only variant 0/1(H5)/2(H6); tx_mode=1 only");

static int tx_aux_reg = 0x5a;
module_param(tx_aux_reg, int, 0644);
MODULE_PARM_DESC(tx_aux_reg, "H6 aux reg after len (default 0x5a)");

static int tx_aux_val = 1;
module_param(tx_aux_val, int, 0644);
MODULE_PARM_DESC(tx_aux_val, "H6 aux value (default 1)");

/*
 * Default kick left at 0x8f for param compatibility but NEVER used unless
 * tx_mode=2. That value wedged ICC on 2026-12-18 — treat as unproven.
 */
static int tx_kick_reg = 0x8f;
module_param(tx_kick_reg, int, 0644);
MODULE_PARM_DESC(tx_kick_reg, "TX kick/control register (UNPROVEN default 0x8f)");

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
 * tx_mode replaces the old tx_hw boolean:
 *   0 = soft-NACK (default, safe)
 *   1 = fill only
 *   2 = fill+kick
 * Legacy: tx_hw=1 maps to tx_mode=2 for old scripts — but default stays 0.
 */
static int tx_mode = PS4_CEC_TX_SOFT;
module_param(tx_mode, int, 0644);
MODULE_PARM_DESC(tx_mode,
		 "0=soft-NACK (default), 1=fill-only, 2=fill+kick (UNPROVEN)");

/* Back-compat with earlier modules / helpers */
static int tx_hw = -1;
module_param(tx_hw, int, 0644);
MODULE_PARM_DESC(tx_hw, "legacy: -1=use tx_mode, 0=soft, 1=force tx_mode=2");

struct ps4_cec_priv {
	struct i2c_client *client;
	struct cec_adapter *adap;
	struct delayed_work rx_work;
	struct work_struct tx_work;
	struct mutex xfer_lock;	/* serialize ICC SMBus vs RX poll */
	struct cec_msg pending_tx;
	u8 pending_attempts;
	u32 pending_sft;	/* signal_free_time from CEC core */
	atomic_t tx_busy;
	bool enabled;
	u8 log_addr;
};

static struct i2c_client *ps4_cec_auto_client;

static int ps4_cec_effective_mode(void)
{
	if (tx_hw == 0)
		return PS4_CEC_TX_SOFT;
	if (tx_hw == 1)
		return PS4_CEC_TX_KICK;
	if (tx_mode < PS4_CEC_TX_SOFT)
		return PS4_CEC_TX_SOFT;
	if (tx_mode > PS4_CEC_TX_KICK)
		return PS4_CEC_TX_KICK;
	return tx_mode;
}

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
	/* H5/H6 variants only in fill-only mode — never alter len/aux before kick. */
	if (ps4_cec_effective_mode() == PS4_CEC_TX_FILL && tx_fill_variant == 1)
		return ps4_cec_wr(client, (u8)tx_len_reg, (u8)(msg->len | 0x80));
	ret = ps4_cec_wr(client, (u8)tx_len_reg, msg->len);
	if (ret < 0 ||
	    ps4_cec_effective_mode() != PS4_CEC_TX_FILL || tx_fill_variant != 2)
		return ret;
	return ps4_cec_wr(client, (u8)tx_aux_reg, (u8)tx_aux_val);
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

	if (!mutex_trylock(&priv->xfer_lock))
		goto rearm;

	total = ps4_cec_rd(client, PS4_CEC_REG_RX_TOTAL);
	if (total <= 0) {
		mutex_unlock(&priv->xfer_lock);
		goto rearm;
	}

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
				mutex_unlock(&priv->xfer_lock);
				goto rearm;
			}
			msg.msg[i] = (u8)v;
		}
		cec_received_msg(priv->adap, &msg);
		total = ps4_cec_rd(client, PS4_CEC_REG_RX_TOTAL);
	}
	mutex_unlock(&priv->xfer_lock);

rearm:
	if (priv->enabled)
		schedule_delayed_work(&priv->rx_work,
				      msecs_to_jiffies(max(poll_ms, 10)));
}

/*
 * Hardware TX runs on a workqueue so adap_transmit never sleeps on ICC.
 * ALWAYS call cec_transmit_attempt_done — never leave cec-ctl blocked.
 */
static void ps4_cec_tx_workfn(struct work_struct *work)
{
	struct ps4_cec_priv *priv =
		container_of(work, struct ps4_cec_priv, tx_work);
	struct i2c_client *client = priv->client;
	struct cec_msg msg;
	int mode = ps4_cec_effective_mode();
	int ret;
	u8 status = CEC_TX_STATUS_NACK;

	memcpy(&msg, &priv->pending_tx, sizeof(msg));

	if (mode == PS4_CEC_TX_SOFT)
		goto done;

	mutex_lock(&priv->xfer_lock);
	ret = ps4_cec_push_msg(client, &msg);
	if (ret < 0) {
		status = CEC_TX_STATUS_ERROR;
		mutex_unlock(&priv->xfer_lock);
		dev_warn_ratelimited(&client->dev, "TX fill err %d\n", ret);
		goto done;
	}
	if (mode == PS4_CEC_TX_KICK) {
		unsigned int wait_us;
		unsigned int tries = priv->pending_attempts ?
			priv->pending_attempts : 1U;
		unsigned int n;

		if (tries > 3U)
			tries = 3U;
		/* CEC signal-free-time units → µs; hard-cap to avoid ICC stack. */
		wait_us = priv->pending_sft ? priv->pending_sft * 2400U : 500U;
		if (wait_us > 2000U)
			wait_us = 2000U;

		dev_warn_ratelimited(&client->dev,
				     "TX kick reg=0x%02x bit=%d tries=%u (UNPROVEN)\n",
				     tx_kick_reg, tx_kick_bit, tries);
		for (n = 0; n < tries; n++) {
			ret = ps4_cec_kick_tx(client);
			if (ret < 0) {
				status = CEC_TX_STATUS_ERROR;
				mutex_unlock(&priv->xfer_lock);
				dev_warn_ratelimited(&client->dev,
						     "TX kick err %d\n", ret);
				goto done;
			}
			usleep_range(wait_us, wait_us + 500U);
		}
	}
	mutex_unlock(&priv->xfer_lock);

	if (tx_optimistic)
		status = CEC_TX_STATUS_OK;
	else
		status = CEC_TX_STATUS_NACK;

done:
	cec_transmit_attempt_done(priv->adap, status);
	atomic_set(&priv->tx_busy, 0);
}

static int ps4_cec_adap_enable(struct cec_adapter *adap, bool enable)
{
	struct ps4_cec_priv *priv = cec_get_drvdata(adap);

	priv->enabled = enable;
	if (enable) {
		/* Do not poke kick_reg here — that path wedged ICC. */
		schedule_delayed_work(&priv->rx_work,
				      msecs_to_jiffies(max(poll_ms, 10)));
	} else {
		cancel_delayed_work_sync(&priv->rx_work);
		cancel_work_sync(&priv->tx_work);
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
	int mode = ps4_cec_effective_mode();

	if (!msg || msg->len == 0 || msg->len > PS4_CEC_TX_MAX) {
		cec_transmit_attempt_done(adap, CEC_TX_STATUS_ERROR);
		return 0;
	}

	if (mode == PS4_CEC_TX_SOFT) {
		/* Still record timing args so the symbols stay live for gates. */
		priv->pending_attempts = attempts;
		priv->pending_sft = signal_free_time;
		cec_transmit_attempt_done(adap, CEC_TX_STATUS_NACK);
		return 0;
	}

	if (atomic_cmpxchg(&priv->tx_busy, 0, 1) != 0) {
		cec_transmit_attempt_done(adap, CEC_TX_STATUS_ERROR);
		return 0;
	}

	memcpy(&priv->pending_tx, msg, sizeof(*msg));
	priv->pending_attempts = attempts;
	priv->pending_sft = signal_free_time;
	schedule_work(&priv->tx_work);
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
	int mode;

	priv = devm_kzalloc(&client->dev, sizeof(*priv), GFP_KERNEL);
	if (!priv)
		return -ENOMEM;

	priv->client = client;
	priv->log_addr = CEC_LOG_ADDR_INVALID;
	mutex_init(&priv->xfer_lock);
	atomic_set(&priv->tx_busy, 0);
	i2c_set_clientdata(client, priv);
	INIT_DELAYED_WORK(&priv->rx_work, ps4_cec_rx_poll);
	INIT_WORK(&priv->tx_work, ps4_cec_tx_workfn);

	total = ps4_cec_rd(client, PS4_CEC_REG_RX_TOTAL);
	len = ps4_cec_rd(client, PS4_CEC_REG_RX_LEN);
	peek = ps4_cec_rd(client, PS4_CEC_REG_RX_FIFO);
	err = ps4_cec_rd(client, PS4_CEC_REG_RX_ERR);
	mode = ps4_cec_effective_mode();
	dev_info(&client->dev,
		 "MN864729 CEC id=%s @0x%02x RX total=%d len=%d fifo=%d err=%d; TX base=0x%02x len=0x%02x kick=0x%02x mode=%d (0=soft 1=fill 2=kick)\n",
		 id ? id->name : DRV_NAME, client->addr, total, len, peek, err,
		 tx_data_base, tx_len_reg, tx_kick_reg, mode);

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
	cancel_work_sync(&priv->tx_work);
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
		pr_info(DRV_NAME ": bound to icc 0x%02x (Orbis path=EMC cec_task; Linux=ICC I2C)\n",
			info.addr);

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
