#!/bin/sh
# DEPRECATED shim — real initramfs watchdog is ps4-boot-watchdog.sh (SoT).
# Kept so old references still resolve.
exec /bin/ps4-boot-watchdog.sh "$@"
