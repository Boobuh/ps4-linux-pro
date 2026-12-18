#!/bin/bash
# Probe whether this neocine/Baikal boot can do userspace HDMI-CEC (/dev/cec*).
# Safe read-only. Run on Arch: sudo bash ps4-hdmi-cec-probe.sh
# Writes: /tmp/ps4-hdmi-cec-probe.txt (+ optional copy under /ps4hdd/system/boot/)
set -u
OUT=${1:-/tmp/ps4-hdmi-cec-probe.txt}
{
  echo "=== ps4-hdmi-cec-probe $(date -Is 2>/dev/null || date) ==="
  echo "uname: $(uname -a 2>/dev/null || echo '?')"
  echo
  echo "--- /dev/cec* ---"
  ls -la /dev/cec* 2>&1 || echo "(none)"
  echo
  echo "--- modules (cec / drm cec) ---"
  lsmod 2>/dev/null | grep -iE 'cec|drm' || echo "(no cec-ish modules loaded)"
  echo
  echo "--- CONFIG hints (if /proc/config.gz) ---"
  if [[ -r /proc/config.gz ]]; then
    zcat /proc/config.gz 2>/dev/null | grep -E 'CONFIG_CEC|CONFIG_MEDIA_CEC|DRM_AMD_DC_DCN' | head -40 || true
  else
    echo "(no /proc/config.gz)"
  fi
  echo
  echo "--- DRM connector HDMI-A-* ---"
  for d in /sys/class/drm/card*-HDMI-A-*; do
    [[ -e "$d" ]] || continue
    echo "== $d =="
    for f in status enabled dpms link-status edid; do
      [[ -e "$d/$f" ]] || continue
      if [[ "$f" == edid ]]; then
        echo "  edid_bytes=$(wc -c <"$d/$f" 2>/dev/null || echo 0)"
      else
        echo "  $f=$(cat "$d/$f" 2>/dev/null | tr -d '\n')"
      fi
    done
  done
  echo
  echo "--- debugfs force (must stay unspecified) ---"
  for f in /sys/kernel/debug/dri/*/HDMI-A-*/force; do
    [[ -e "$f" ]] || continue
    echo "  $f=$(cat "$f" 2>/dev/null | tr -d '\n')"
  done
  echo
  echo "--- ALSA ELD (monitor_present often flips on Bravia switch) ---"
  for e in /proc/asound/card*/eld*; do
    [[ -e "$e" ]] || continue
    echo "== $e =="
    grep -E 'monitor_present|eld_valid|monitor_name|connection_type' "$e" 2>/dev/null || head -5 "$e"
  done
  echo
  echo "--- i2c adapters (want name 'icc') ---"
  if [[ -d /sys/class/i2c-adapter ]]; then
    for a in /sys/class/i2c-adapter/i2c-*; do
      [[ -e "$a" ]] || continue
      name=$(cat "$a/name" 2>/dev/null || echo '?')
      echo "  $(basename "$a"): $name"
    done
  else
    echo "(no /sys/class/i2c-adapter)"
  fi
  echo
  echo "--- ICC bus SMBus peek (7-bit 0x3d ← f0f 0x7A; needs i2c-dev + root) ---"
  ICC_N=""
  for a in /sys/class/i2c-adapter/i2c-*; do
    [[ -e "$a/name" ]] || continue
    if [[ "$(cat "$a/name" 2>/dev/null)" == "icc" ]]; then
      ICC_N="${a##*-}"
      break
    fi
  done
  if [[ -n "$ICC_N" ]] && command -v i2cget >/dev/null; then
    echo "  icc adapter = i2c-$ICC_N"
    for addr in 0x3d 0x40 0x10; do
      for reg in 0x61 0x62 0x63 0x69; do
        val=$(i2cget -y "$ICC_N" "$addr" "$reg" 2>/dev/null || echo ERR)
        echo "  i2cget $addr reg $reg = $val"
      done
    done
  elif [[ -z "$ICC_N" ]]; then
    echo "  (icc adapter not found — unexpected on neocine)"
  else
    echo "  (i2cget missing — pacman -S i2c-tools when convenient)"
  fi
  echo
  echo "--- cec-ctl / cec-client ---"
  command -v cec-ctl >/dev/null && cec-ctl -h 2>&1 | head -3 || echo "cec-ctl not installed"
  command -v cec-client >/dev/null && echo "cec-client: present" || echo "cec-client: absent"
  echo
  echo "=== verdict ==="
  if ls /dev/cec* >/dev/null 2>&1; then
    echo "CEC_USERSPACE=yes — /dev/cec* exists; try cec-ctl (still may lack PS4 bridge TX)"
  else
    echo "CEC_USERSPACE=no — no /dev/cec* on this kernel (expected until CONFIG_PS4_CEC)."
    echo "Path: vendor/ps4-mn864729-cec + neocine rebuild (same pipeline as ps4_gbe)."
    echo "Until then: mode-bounce recovery only. See docs/PS4-HDMI-CEC.md"
  fi
} | tee "$OUT"
chmod a+rw "$OUT" 2>/dev/null || true
for d in /ps4hdd/system/boot /data/linux/boot; do
  [[ -d "$d" ]] || continue
  cp -f "$OUT" "$d/ps4-hdmi-cec-probe.txt" 2>/dev/null || true
  chmod 0666 "$d/ps4-hdmi-cec-probe.txt" 2>/dev/null || true
done
echo "Wrote $OUT"
