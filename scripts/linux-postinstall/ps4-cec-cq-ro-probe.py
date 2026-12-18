#!/usr/bin/env python3
"""
PS4 MN864729 — READ-ONLY CQ dump via /dev/icc (ICC major 0x10).

Same 16-bit page:offset command queue as amdgpu ps4_bridge.c.
f0f Aux Hax 4 emulator:
  page 0x10 = IRQ (0xf2/0xf4/0xf7/0xff)
  page 0x80 = CEC buffers (RX 0x61/0x62/0x63/0x69)

NEVER-AGAIN: CMD_READ only. No WRITE / MASK / WAIT_*. No tx_mode=2.
No full page-scan (256×N) — that piles ICC D-state.
"""
from __future__ import annotations

import argparse
import ctypes
import fcntl
import os
import sys
import time

ICC_MAJOR_CHR = 73  # 'I'
ICC_CMD_SIZE = 40


def _iorw(type_: int, nr: int, size: int) -> int:
    return (3 << 30) | ((size & 0x3FFF) << 16) | ((type_ & 0xFF) << 8) | (nr & 0xFF)


ICC_IOCTL_CMD = _iorw(ord("I"), 1, ICC_CMD_SIZE)

# i2c-dev SMBus
I2C_SLAVE = 0x0703
I2C_SMBUS = 0x0720
I2C_SMBUS_READ = 1
I2C_SMBUS_BYTE_DATA = 2


class IccCmd(ctypes.Structure):
    _fields_ = [
        ("major", ctypes.c_uint8),
        ("minor", ctypes.c_uint16),
        ("data", ctypes.c_void_p),
        ("length", ctypes.c_uint16),
        ("reply", ctypes.c_void_p),
        ("reply_length", ctypes.c_uint16),
    ]


class I2cSmbusData(ctypes.Union):
    _fields_ = [
        ("byte", ctypes.c_uint8),
        ("word", ctypes.c_uint16),
        ("block", ctypes.c_uint8 * 34),
    ]


class I2cSmbusIoctlData(ctypes.Structure):
    _fields_ = [
        ("read_write", ctypes.c_uint8),
        ("command", ctypes.c_uint8),
        ("size", ctypes.c_uint32),
        ("data", ctypes.POINTER(I2cSmbusData)),
    ]


assert ctypes.sizeof(IccCmd) == ICC_CMD_SIZE


def ensure_icc_node(path: str) -> None:
    if os.path.exists(path):
        return
    os.mknod(path, 0o600 | 0o020000, os.makedev(ICC_MAJOR_CHR, 0))


def build_cq_read_req(addrs: list[int], count_each: int = 1) -> bytes:
    """Match ps4_bridge cq_init(code=4) + cq_read + cq_exec framing."""
    cmdbuf = bytearray()
    for addr in addrs:
        # i2c_cmd_hdr: major, length, minor, count — length includes hdr+payload
        payload = bytes(
            [
                count_each & 0xFF,
                (addr >> 8) & 0xFF,
                addr & 0xFF,
                0,
            ]
        )
        hdr_len = 4 + len(payload)  # 8
        cmdbuf += bytes([1, hdr_len, 1, 1])  # READ major=1 minor=1 count=1
        cmdbuf += payload
    n = len(addrs)
    # req: code, length (sizeof entire req), count, cmdbuf
    req_len = 4 + len(cmdbuf)
    return bytes([4]) + req_len.to_bytes(2, "little") + bytes([n]) + bytes(cmdbuf)


def cq_exec(fd: int, req: bytes) -> tuple[bytes, int]:
    data_buf = (ctypes.c_uint8 * len(req)).from_buffer_copy(req)
    reply_cap = 0x800
    reply_buf = (ctypes.c_uint8 * reply_cap)()
    cmd = IccCmd()
    cmd.major = 0x10
    cmd.minor = 0
    cmd.data = ctypes.addressof(data_buf)
    cmd.length = len(req)
    cmd.reply = ctypes.addressof(reply_buf)
    cmd.reply_length = reply_cap
    rc = fcntl.ioctl(fd, ICC_IOCTL_CMD, cmd)
    if rc < 0:
        raise OSError(-rc if rc < 0 else rc, "ICC_IOCTL_CMD")
    return bytes(reply_buf[: max(int(rc), 0)]), int(rc)


def read_one(fd: int, addr: int) -> int:
    raw, rc = cq_exec(fd, build_cq_read_req([addr], 1))
    if rc < 5:
        raise RuntimeError(f"CQ 0x{addr:04x} short reply rc={rc}")
    if raw[0] != 0 or raw[1] != 0:
        raise RuntimeError(f"CQ 0x{addr:04x} status {raw[0]},{raw[1]} raw={raw[:16].hex()}")
    # ps4_bridge: reply.databuf[3] with header res1,res2,unk1,unk2,count → index 8
    if rc <= 8:
        raise RuntimeError(f"CQ 0x{addr:04x} no data rc={rc} raw={raw[:rc].hex()}")
    return raw[8]


def smbus_read_byte(bus: int, addr7: int, reg: int) -> int:
    path = f"/dev/i2c-{bus}"
    data = I2cSmbusData()
    args = I2cSmbusIoctlData(
        read_write=I2C_SMBUS_READ,
        command=reg & 0xFF,
        size=I2C_SMBUS_BYTE_DATA,
        data=ctypes.pointer(data),
    )
    fd = os.open(path, os.O_RDWR)
    try:
        fcntl.ioctl(fd, I2C_SLAVE, addr7)
        fcntl.ioctl(fd, I2C_SMBUS, args)
        return int(data.byte)
    finally:
        os.close(fd)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--icc", default="/dev/icc")
    ap.add_argument("--i2c-bus", type=int, default=0)
    ap.add_argument("--i2c-addr", type=int, default=0x3D)
    ap.add_argument("-o", "--output", default="")
    args = ap.parse_args()

    lines: list[str] = []

    def log(msg: str) -> None:
        print(msg, flush=True)
        lines.append(msg)

    ensure_icc_node(args.icc)
    log(f"# ps4-cec-cq-ro-probe READ-ONLY  {time.strftime('%Y-%m-%dT%H:%M:%S')}")
    log(f"# icc={args.icc} ioctl=0x{ICC_IOCTL_CMD:08x} sizeof(icc_cmd)={ICC_CMD_SIZE}")

    fd = os.open(args.icc, os.O_RDWR)
    try:
        log("## anchors (CQ 16-bit — proves userspace CQ path)")
        for addr, name in (
            (0x7008, "TMONREG/HPD"),
            (0x10F6, "bridge wait site"),
            (0x7005, "TSYSCTRL"),
        ):
            try:
                v = read_one(fd, addr)
                log(f"CQ 0x{addr:04x}=0x{v:02x}  # {name}")
            except Exception as e:
                log(f"CQ 0x{addr:04x}=ERR {e}")

        windows: list[tuple[str, list[int]]] = [
            ("IRQ page 0x10 (f0f)", list(range(0x10F0, 0x1100))),
            ("CEC page 0x80 TX/RX", list(range(0x8050, 0x8070))),
            (
                "CEC page 0x80 control tail",
                list(range(0x8080, 0x8090)) + [0x808C, 0x808D, 0x808F],
            ),
            ("page 0x00 low", list(range(0x0000, 0x0010))),
        ]
        for title, addrs in windows:
            log(f"## {title}")
            for addr in addrs:
                try:
                    v = read_one(fd, addr)
                    log(f"CQ 0x{addr:04x}=0x{v:02x}")
                except Exception as e:
                    log(f"CQ 0x{addr:04x}=ERR {e}")
                    break

        log(f"## SMBus i2c-{args.i2c_bus} @{args.i2c_addr:#x} vs CQ page 0x80")
        for reg in (0x50, 0x59, 0x61, 0x62, 0x63, 0x69, 0x80, 0x8D, 0x8F):
            try:
                sm = smbus_read_byte(args.i2c_bus, args.i2c_addr, reg)
            except Exception as e:
                sm = None
                sm_err = str(e)
            else:
                sm_err = ""
            try:
                cq = read_one(fd, 0x8000 | reg)
                cq_s = f"0x{cq:02x}"
            except Exception as e:
                cq_s = f"ERR:{e}"
                cq = None
            tag = ""
            if isinstance(cq, int) and sm is not None:
                tag = " MATCH" if cq == sm else " DIFF"
            sm_s = f"0x{sm:02x}" if sm is not None else f"ERR:{sm_err}"
            log(f"SMBus 0x{reg:02x}={sm_s}  CQ 0x80{reg:02x}={cq_s}{tag}")
    finally:
        os.close(fd)

    log("# DONE — reads only; leave tx_mode=0")
    if args.output:
        with open(args.output, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except KeyboardInterrupt:
        raise SystemExit(130)
