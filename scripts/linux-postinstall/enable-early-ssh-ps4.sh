#!/usr/bin/env bash
# DISABLED 2026-12-16 — boot-time SSH (early-ssh / dropbear) was a bad idea.
# Do not enable networking SSH during boot. Normal Arch sshd after desktop is fine.
set -euo pipefail
echo "enable-early-ssh-ps4: DISABLED (no SSH during boot) — refusing"
exit 0
