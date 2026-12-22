#!/usr/bin/env python3
"""RETIRED 2026-12-22 — the PS4 tray uses JWM's own <Clock> again (stock layout).

The old mid-tray overlay clock (a separate Gtk window over a tray Spacer) was removed:
JWM keeps the tray above normal windows, so after a tray repaint the overlay stayed
mapped but hidden under the tray, and its keep-alive only checked Map State, so the
date/time never came back. Its flat 48 px box also never matched the tray outline.

This stub exists only because older boot/heal scripts check that this file is present
and large enough (>= 500 bytes) and may still launch it. It exits immediately.
See docs/PS4-TRAY-STOCK.md.
"""
import sys

sys.exit(0)
