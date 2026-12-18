#!/usr/bin/env bash
# Failsafe: validate start menu + tray SoT; restore saved default when anything is wrong.
#
# Golden standard (2026-12-17 Lightshot-proven):
#   - Start menu (RootMenu 8, favorites, Applications include, mushroom → root:8)
#   - Tray: height 48, clock mid (Spacers), shortcuts (lightshot…sound), Dock(language)
#   - Language = ps4-kb-tray StatusIcon (live EN/UA, never jwm -reload on toggle)
#   - Mid-tray clock = ps4-tray-clock overlay (NOT JWM <Clock> — avoids tray blink)
#   - ps4-tray.conf (order, height, icon_size; language|applet)
#
# Restores from ~/.ps4-linux-pro-ui-safe / HDD /usr share / repo asset when bad,
# then re-applies tray order + kb-tray. Soft-restarts jwm when X is up.
#
# Usage:
#   sudo ps4-jwmrc-failsafe.sh [user]          # check + restore if needed
#   sudo ps4-jwmrc-failsafe.sh check [user]    # check only (exit 1 if bad)
#   sudo ps4-jwmrc-failsafe.sh status [user]   # print/write status only
#   sudo ps4-jwmrc-failsafe.sh snapshot [user] # if good, refresh saved default
#   sudo ps4-jwmrc-failsafe.sh install [user]  # units + hooks
set -euo pipefail

MIN_BYTES=10000
CMD=run
U=psxita
case "${1:-}" in
  install|check|status|snapshot|run|"")
    [[ -n "${1:-}" && "${1}" != "run" ]] && CMD=$1
    U="${2:-psxita}"
    ;;
  *)
    U="${1:-psxita}"
    CMD=run
    ;;
esac

if [[ "$(id -u)" -ne 0 ]]; then
  exec /usr/bin/sudo -n /bin/bash "$0" "$@"
fi

H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
SAFE_HOME="$H/.ps4-linux-pro-ui-safe"
HDD=/ps4hdd/system/boot
LOG=/var/log/ps4-jwmrc-failsafe.log
STATUS_HDD=$HDD/ps4-start-menu-status.txt
STATUS_TMP=/tmp/ps4-start-menu-status.txt
TRAY_CONF_LIVE=/usr/local/share/ps4/ps4-tray.conf
TRAY_CONF_SAFE=$SAFE_HOME/ps4-tray.conf
TRAY_CONF_HDD=$HDD/ps4-tray.conf

# Unified LOGGER SoT — never echo >>ps4-boot.log
_blog() {
  local msg="$*"
  if ! command -v ps4_boot_log >/dev/null 2>&1; then
    # shellcheck source=/dev/null
    for _p in /usr/local/lib/ps4-boot-paths.sh /bin/ps4-boot-paths.sh "$HDD/ps4-boot-paths.sh"; do
      [[ -f "$_p" ]] || continue
      # shellcheck disable=SC1090
      . "$_p" 2>/dev/null || true
      break
    done
  fi
  if command -v ps4_boot_log >/dev/null 2>&1; then
    ps4_boot_log jwmrc "$msg"
    return 0
  fi
  for _b in /usr/local/sbin/ps4-boot-log.sh /bin/ps4-boot-log.sh "$HDD/ps4-boot-log.sh"; do
    [[ -x "$_b" ]] || continue
    PS4_BLOG_STAGE=jwmrc PS4_BLOG_FORCE=1 "$_b" info "$msg" >/dev/null 2>&1 || true
    return 0
  done
}
log() {
  local msg="$*"
  echo "$(date -Is 2>/dev/null || date) $msg" >>"$LOG" 2>/dev/null || true
  _blog "$msg"
}

# In-place rename: live menus kept "Return to ORBIS OS" after SoT → Reboot (db2b950).
# Must run before stamp short-circuit so a good stamp cannot freeze the old label.
normalize_reboot_label() {
  local f=$1
  [[ -f "$f" ]] || return 0
  python3 - "$f" <<'PY' 2>/dev/null || true
import pathlib, sys
p = pathlib.Path(sys.argv[1])
try:
    t = p.read_text(encoding="utf-8", errors="replace")
except OSError:
    raise SystemExit(0)
orig = t
for old in (
    'label="Return to ORBIS OS"',
    "label='Return to ORBIS OS'",
    'label="Return to ORBIS"',
    "label='Return to ORBIS'",
    'label="Return to Orbis OS"',
    'label="Return to Orbis"',
):
    t = t.replace(old, 'label="Reboot"')
if t != orig:
    p.write_text(t, encoding="utf-8")
    print("renamed-reboot-label", p)
PY
}

normalize_reboot_labels_all() {
  local f
  for f in "$H/.jwmrc" "$H"/.jwmrc-en_US "$H"/.jwmrc-uk_UA \
           "$H"/.jwmrc-de_DE "$H"/.jwmrc-es_ES "$H"/.jwmrc-fr_FR "$H"/.jwmrc-it_IT \
           "$SAFE_HOME/.jwmrc" \
           /usr/local/share/ps4-linux-pro/jwmrc-safe-default.xml \
           "$HDD/jwmrc-safe-default.xml"; do
    normalize_reboot_label "$f"
  done
}

# Structural start-menu + tray SoT gate — not just size.
is_good_jwmrc() {
  local f=$1
  [[ -f "$f" ]] || return 1
  python3 - "$f" "$MIN_BYTES" <<'PY'
import re, sys
path, min_b = sys.argv[1], int(sys.argv[2])
try:
    t = open(path, encoding="utf-8", errors="replace").read()
except OSError:
    sys.exit(1)
if len(t) < min_b:
    sys.exit(1)
need = [
    "</Tray>",
    "</JWM>",
    'RootMenu onroot="8"',
    "ps4-jwm-xdgmenu",
    "PS4-START-FAVORITES-BEGIN",
    "PS4-START-FAVORITES-END",
    'label="Applications"',  # xdg categories must be nested, not flat
    'label="Reboot"',  # NEVER-AGAIN: not "Return to ORBIS OS"
    # Tray SoT
    "ps4-tray-order-lock.sh",
    'Tray height="',
    "PS4-TRAY-SHORTCUTS-BEGIN",
    "PS4-TRAY-SHORTCUTS-END",
    "ps4-tray-shortcut.sh",
    "<Dock",
    "ps4-kb-tray",  # live language StatusIcon launcher
    "ps4-tray-clock",  # isolated mid-tray clock (not JWM <Clock>)
]
for n in need:
    if n not in t:
        sys.exit(1)
# Language must NOT be a TrayButton (that forced full-tray jwm -reload)
if re.search(r'<TrayButton[^>]*icon="ps4-lang-tray', t):
    sys.exit(1)
# NEVER-AGAIN: JWM <Clock %S> redraws entire tray → TaskList blink.
# Mid-tray slot must be Spacer + overlay (PS4-TRAY-CLOCK markers), not <Clock>.
if "<Clock" in t:
    sys.exit(1)
if "PS4-TRAY-CLOCK-BEGIN" not in t or "PS4-TRAY-CLOCK-END" not in t:
    sys.exit(1)
if not re.search(r"PS4-TRAY-CLOCK-BEGIN.*?Spacer width=\"\d+\".*?PS4-TRAY-CLOCK-END", t, re.S):
    sys.exit(1)
# Flat dump of categories into RootMenu = the tall broken menu
if 'label="Accessories"' in t and 'label="Applications"' in t:
    root = re.search(r'<RootMenu onroot="8">(.*?)</RootMenu>', t, re.S)
    if root and 'label="Accessories"' in root.group(1) and 'Include>exec: /usr/local/bin/ps4-jwm-xdgmenu' in root.group(1):
        body = root.group(1)
        static = re.sub(r"<Include>.*?</Include>", "", body, flags=re.S)
        if 'label="Accessories"' in static:
            sys.exit(1)
# Start tray button → root:8
if not re.search(r'<TrayButton[^>]*>\s*root:8\s*</TrayButton>', t):
    if "psxita-tray" not in t or "root:8" not in t:
        sys.exit(1)
# Orphan BEGIN without END (next sed would wipe start menu)
for m in re.finditer(r"<!-- (PS4-[A-Z0-9-]+)-BEGIN -->", t):
    name = m.group(1)
    end = f"<!-- {name}-END -->"
    if end not in t[m.start():]:
        sys.exit(1)
# Reject per-icon tray starters (race / order drift) — SoT owns these
# Allowed: order-lock, kb-layout apply-default, ps4-kb-tray (language StatusIcon)
startup = re.search(r"<StartupCommand>(.*?)</StartupCommand>", t, re.S)
if startup:
    banned = re.compile(
        r"(ps4-pasystray|ps4-nm-applet|ps4-lan-tray|ps4-lightshot-tray|ps4-kb-tray-applet|"
        r"ps4-lan-tray-applet|ps4-lightshot-tray-applet|ps4-wifi-tray-applet|"
        r"ps4-blueman-backend|/usr/bin/pasystray|/usr/bin/nm-applet|/usr/bin/blueman-tray)"
    )
    for line in startup.group(1).splitlines():
        if "ps4-tray-order-lock" in line:
            continue
        if "ps4-kb-layout" in line:
            continue
        if re.search(r"/usr/local/bin/ps4-kb-tray(\s|&)", line):
            continue  # golden: live language glyph
        if re.search(r"/usr/local/bin/ps4-tray-clock(\s|&)", line):
            continue  # golden: isolated mid-tray clock
        if banned.search(line) or re.search(r"ps4-lan-tray(\s|&)", line):
            sys.exit(1)
# Must have ≥4 shortcut TrayButtons INSIDE <Tray> (not orphaned after </JWM>)
tray = re.search(r"<Tray\b[^>]*>.*?</Tray>", t, re.S)
if not tray or tray.group(0).count("ps4-tray-shortcut.sh") < 4:
    sys.exit(1)
if "<Dock" not in (tray.group(0) if tray else ""):
    sys.exit(1)
# Orphans after </JWM> = broken sot insert
if re.search(r"</JWM>\s*<!-- PS4-TRAY-SHORTCUTS-BEGIN", t):
    sys.exit(1)
sys.exit(0)
PY
}

is_good_tray_conf() {
  local f=${1:-$TRAY_CONF_LIVE}
  [[ -f "$f" ]] || return 1
  grep -qE '^height=' "$f" || return 1
  grep -qE '^icon_size=' "$f" || return 1
  grep -qE '^sound\|' "$f" || return 1
  grep -qE '^lightshot\|' "$f" || return 1
  grep -qE '^wifi\|' "$f" || return 1
  grep -qE '^bluetooth\|' "$f" || return 1
  # language = applet (StatusIcon), not shortcut TrayButton
  grep -qE '^language\|applet\|' "$f" || return 1
  # lan is optional so older safe snapshots still validate
  return 0
}

# Boot-speed: a full python pass is ~10s on this disk and used to run three
# times before X (systemd unit + ui-heal + desktop-pre). mtime+size of the
# three jwmrcs and tray.conf is enough to skip when nothing changed.
JWM_STAMP=/var/lib/ps4/jwmrc-ok.stamp
JWM_STAMP_HDD=$HDD/ps4-jwmrc-ok.stamp

jwmrc_fingerprint() {
  local f mt sz
  for f in "$H/.jwmrc" "$H/.jwmrc-en_US" "$H/.jwmrc-uk_UA" "$TRAY_CONF_LIVE"; do
    [[ -f "$f" ]] || return 1
    mt=$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null) || return 1
    sz=$(stat -c %s "$f" 2>/dev/null || stat -f %z "$f" 2>/dev/null) || return 1
    printf '%s|%s|%s\n' "$f" "$mt" "$sz"
  done
}

jwmrc_stamp_matches() {
  local cur stamp
  cur=$(jwmrc_fingerprint) || return 1
  [[ -n "$cur" ]] || return 1
  for stamp in "$JWM_STAMP" "$JWM_STAMP_HDD"; do
    [[ -f "$stamp" ]] || continue
    [[ "$(cat "$stamp" 2>/dev/null)" == "$cur" ]] && return 0
  done
  return 1
}

jwmrc_stamp_write() {
  local cur
  cur=$(jwmrc_fingerprint) || return 0
  [[ -n "$cur" ]] || return 0
  mkdir -p /var/lib/ps4 2>/dev/null || true
  printf '%s\n' "$cur" >"$JWM_STAMP" 2>/dev/null || true
  printf '%s\n' "$cur" >"$JWM_STAMP_HDD" 2>/dev/null || true
}

describe_start_menu() {
  local f=$1
  python3 - "$f" <<'PY'
import hashlib, re, sys
from pathlib import Path
path = Path(sys.argv[1])
if not path.is_file():
    print("state=MISSING")
    print("path=%s" % path)
    print("reason=no ~/.jwmrc")
    raise SystemExit(0)
t = path.read_text(encoding="utf-8", errors="replace")
sha = hashlib.sha256(t.encode()).hexdigest()[:16]
issues = []
if len(t) < 10000:
    issues.append("too_small=%d" % len(t))
for n in ("</Tray>", "</JWM>", 'RootMenu onroot="8"', "ps4-jwm-xdgmenu",
          "PS4-START-FAVORITES-BEGIN", "PS4-START-FAVORITES-END"):
    if n not in t:
        issues.append("missing:%s" % n.replace(" ", "_"))
if not re.search(r"root:8", t):
    issues.append("missing:tray_root8")
for m in re.finditer(r"<!-- (PS4-[A-Z0-9-]+)-BEGIN -->", t):
    name = m.group(1)
    if f"<!-- {name}-END -->" not in t[m.start():]:
        issues.append("orphan_begin:%s" % name)
m = re.search(r'<RootMenu onroot="8">(.*?)</RootMenu>', t, re.S)
progs = menus = 0
has_inc = False
if m:
    body = m.group(1)
    progs = body.count("<Program")
    menus = body.count("<Menu")
    has_inc = "Include" in body
else:
    issues.append("no_rootmenu_8")
state = "OK" if not issues else "BAD"
print("state=%s" % state)
print("path=%s" % path)
print("bytes=%d" % len(t))
print("sha256_16=%s" % sha)
print("root8_programs=%d" % progs)
print("root8_menus=%d" % menus)
print("apps_include=%s" % ("yes" if has_inc else "no"))
print("favorites=%s" % ("yes" if "PS4-START-FAVORITES-BEGIN" in t else "no"))
print("tray_start=%s" % ("yes" if "psxita-tray" in t and "root:8" in t else "no"))
print("tray_sot=%s" % ("yes" if "ps4-tray-order-lock.sh" in t else "no"))
print("tray_height=%s" % ("yes" if 'Tray height="' in t else "no"))
if issues:
    print("issues=%s" % ",".join(issues))
else:
    print("issues=none")
print("menu_id=jwm-root8-tray-safe-default")
PY
}

write_status() {
  local f=$H/.jwmrc out
  out=$(describe_start_menu "$f" 2>/dev/null || echo -e "state=ERROR\npath=$f")
  {
    echo "# PS4 start menu status — $(date -Is 2>/dev/null || date)"
    echo "$out"
    if is_good_jwmrc "$f" 2>/dev/null; then
      echo "validated=yes"
      echo "action=none"
    else
      echo "validated=no"
    fi
  } | tee "$STATUS_TMP" >"$STATUS_HDD" 2>/dev/null || tee "$STATUS_TMP" >/dev/null
  # also mirror for easy SSH
  cp -f "$STATUS_TMP" "$H/ps4-start-menu-status.txt" 2>/dev/null || true
  chown "$U:$U" "$H/ps4-start-menu-status.txt" 2>/dev/null || true
  # Boot-log SoT: one stamped summary — never raw key=value spam on stdout
  local st
  st=$(printf '%s\n' "$out" | awk -F= '/^state=/{print $2; exit}')
  _blog "start-menu status state=${st:-?} path=$f (details: $STATUS_HDD)"
}

pick_source() {
  local c
  for c in \
    "$SAFE_HOME/.jwmrc" \
    "$HDD/jwmrc-safe-default.xml" \
    /usr/local/share/ps4-linux-pro/jwmrc-safe-default.xml \
    /home/psxita/dev/ps4-linux-pro/scripts/linux-postinstall/assets/psxitarch-safe-default/jwmrc-default.xml
  do
    is_good_jwmrc "$c" || continue
    echo "$c"
    return 0
  done
  return 1
}

snapshot_good() {
  local f=$H/.jwmrc
  local repo_asset=/home/psxita/dev/ps4-linux-pro/scripts/linux-postinstall/assets/psxitarch-safe-default
  is_good_jwmrc "$f" || { log "snapshot SKIP — current jwmrc not good"; return 1; }
  is_good_tray_conf || { log "snapshot SKIP — tray.conf not golden"; return 1; }
  mkdir -p "$SAFE_HOME" /usr/local/share/ps4-linux-pro /usr/local/share/ps4
  cp -a "$f" "$SAFE_HOME/.jwmrc"
  cp -a "$f" "$SAFE_HOME/.jwmrc-en_US" 2>/dev/null || true
  cp -a "$f" "$SAFE_HOME/.jwmrc-uk_UA" 2>/dev/null || true
  cp -a "$f" "$HDD/jwmrc-safe-default.xml" 2>/dev/null || true
  cp -a "$f" "$HDD/jwmrc-default.xml" 2>/dev/null || true
  cp -a "$f" /usr/local/share/ps4-linux-pro/jwmrc-safe-default.xml 2>/dev/null || true
  # Keep share jwmrc-default.xml in lockstep (restore/heal may read either name)
  cp -a "$f" /usr/local/share/ps4-linux-pro/jwmrc-default.xml 2>/dev/null || true
  # Tray SoT conf
  cp -a "$TRAY_CONF_LIVE" "$TRAY_CONF_SAFE"
  cp -a "$TRAY_CONF_LIVE" "$TRAY_CONF_HDD" 2>/dev/null || true
  cp -a "$TRAY_CONF_LIVE" /usr/local/share/ps4-linux-pro/ps4-tray.conf 2>/dev/null || true
  # Repo asset (when Mac/shared tree is mounted on console)
  if [[ -d "$repo_asset" ]]; then
    cp -a "$f" "$repo_asset/jwmrc-default.xml"
    cp -a "$TRAY_CONF_LIVE" "$repo_asset/ps4-tray.conf"
  fi
  {
    echo "snapshot=$(date -Is 2>/dev/null || date)"
    echo "label=golden-desktop-start-tray-apple-sf"
    echo "covers=desktop,start-menu,tray-sot,lang-statusicon,pager-sf,clock-sf,tray-opacity-1.0"
    echo "golden=2026-12-18"
    echo -n "tray_order_rtl="
    awk -F'|' '/^(sound|bluetooth|wifi|lan|lightshot|language)\|/{printf "%s%s", (n++?",":""), $1}' "$TRAY_CONF_LIVE" 2>/dev/null || true
    echo
    echo "height=$(awk -F= '/^height=/{print $2; exit}' "$TRAY_CONF_LIVE" 2>/dev/null || echo 48)"
    echo "language=ps4-kb-tray StatusIcon (Dock) — no jwm -reload on toggle"
    echo "clock=ps4-tray-clock overlay SF Pro Text 17 (tray-clock.conf); pager TrayStyle/PagerStyle=SF Pro Text-12"
    echo "restore=Start → Restore safe desktop  OR  sudo restore-jwm-safe-default-ps4.sh"
    echo "restore_alt=sudo /usr/local/sbin/ps4-jwmrc-failsafe.sh"
    echo "resnapshot=sudo /usr/local/sbin/snapshot-jwm-tray-safe-ps4.sh"
  } | tee "$SAFE_HOME/TRAY-SAFE-MANIFEST.txt" >"$HDD/TRAY-SAFE-MANIFEST.txt" 2>/dev/null || \
    cat >"$SAFE_HOME/TRAY-SAFE-MANIFEST.txt"
  [[ -d "$repo_asset" ]] && cp -f "$SAFE_HOME/TRAY-SAFE-MANIFEST.txt" "$repo_asset/TRAY-SAFE-MANIFEST.txt" 2>/dev/null || true
  chown -R "$U:$U" "$SAFE_HOME" 2>/dev/null || true
  log "SNAPSHOT golden start-menu+tray ($(wc -c <"$f" | tr -d ' ')B)"
}

restart_jwm_if_up() {
  pgrep -x Xorg >/dev/null 2>&1 || return 0
  local auth=
  for a in "$H/.Xauthority" /tmp/serverauth.*; do
    [[ -f $a ]] || continue
    auth=$a
    break
  done
  if pgrep -u "$U" -x jwm >/dev/null 2>&1; then
    # Prefer -reload; if tray still wrong, exit+respawn (never leave desktop without jwm)
    if ! runuser -u "$U" -- env DISPLAY=:0 ${auth:+XAUTHORITY="$auth"} HOME="$H" \
         jwm -reload >/tmp/ps4-jwm-failsafe-restart.log 2>&1; then
      runuser -u "$U" -- env DISPLAY=:0 ${auth:+XAUTHORITY="$auth"} HOME="$H" \
        jwm -exit >/dev/null 2>&1 || true
      sleep 1
      pgrep -u "$U" -x jwm >/dev/null 2>&1 && kill -9 $(pgrep -u "$U" -x jwm) || true
      sleep 0.3
      runuser -u "$U" -- env DISPLAY=:0 ${auth:+XAUTHORITY="$auth"} HOME="$H" \
        /usr/bin/jwm >/tmp/ps4-jwm-failsafe-restart.log 2>&1 &
      sleep 1
    fi
    log "jwm reload/respawn after restore"
  else
    log "X up but jwm missing — desktop-ensure should relaunch"
  fi
}

restore_tray_conf() {
  local src=
  for src in "$TRAY_CONF_SAFE" "$TRAY_CONF_HDD" /usr/local/share/ps4-linux-pro/ps4-tray.conf; do
    is_good_tray_conf "$src" || continue
    install -d /usr/local/share/ps4
    install -m644 "$src" "$TRAY_CONF_LIVE"
    cp -f "$src" "$TRAY_CONF_HDD" 2>/dev/null || true
    log "RESTORE tray.conf from $src"
    return 0
  done
  log "WARN: no good tray.conf to restore"
  return 1
}

reapply_tray_after_restore() {
  # No X/jwm → nothing to reapply (early boot unit Before=prep)
  pgrep -x Xorg >/dev/null 2>&1 || return 0
  pgrep -u "$U" -x jwm >/dev/null 2>&1 || return 0
  local auth=
  for a in "$H/.Xauthority" /tmp/serverauth.*; do
    [[ -f $a ]] || continue
    auth=$a
    break
  done
  if [[ -x /usr/local/sbin/ps4-tray-apply.sh ]]; then
    # Bound: tray-apply can thrash PNGs for tens of seconds on UFS
    if command -v timeout >/dev/null 2>&1; then
      timeout 15 /usr/local/sbin/ps4-tray-apply.sh "$U" >/tmp/ps4-tray-apply-failsafe.log 2>&1 || true
    else
      /usr/local/sbin/ps4-tray-apply.sh "$U" >/tmp/ps4-tray-apply-failsafe.log 2>&1 || true
    fi
  elif [[ -x /usr/local/sbin/ps4-tray-order-lock.sh ]]; then
    runuser -u "$U" -- env DISPLAY=:0 ${auth:+XAUTHORITY="$auth"} HOME="$H" \
      XDG_RUNTIME_DIR=/run/user/"$(id -u "$U")" \
      /usr/local/sbin/ps4-tray-order-lock.sh once >/tmp/ps4-tray-order-once.log 2>&1 || true
  fi
  # Golden: language StatusIcon must be alive after restore
  if [[ -x /usr/local/bin/ps4-kb-layout.sh ]]; then
    runuser -u "$U" -- env DISPLAY=:0 ${auth:+XAUTHORITY="$auth"} HOME="$H" \
      XDG_RUNTIME_DIR=/run/user/"$(id -u "$U")" \
      /usr/local/bin/ps4-kb-layout.sh apply-default >/tmp/ps4-kb-layout-failsafe.log 2>&1 || true
  elif [[ -x /usr/local/bin/ps4-kb-tray ]]; then
    runuser -u "$U" -- env DISPLAY=:0 ${auth:+XAUTHORITY="$auth"} HOME="$H" \
      XDG_RUNTIME_DIR=/run/user/"$(id -u "$U")" \
      /usr/local/bin/ps4-kb-tray >/tmp/ps4-kb-tray.log 2>&1 &
    disown $! 2>/dev/null || true
  fi
}

restore_all() {
  local src stamp
  src=$(pick_source) || { log "ERROR: no good safe-default jwmrc"; write_status >/dev/null || true; return 1; }
  stamp=$(date +%Y%m%d%H%M%S)
  log "RESTORE start-menu+tray from $src"
  mkdir -p "$SAFE_HOME"
  for f in "$H/.jwmrc" "$H"/.jwmrc-en_US "$H"/.jwmrc-uk_UA \
           "$H"/.jwmrc-de_DE "$H"/.jwmrc-es_ES "$H"/.jwmrc-fr_FR "$H"/.jwmrc-it_IT; do
    base=$(basename "$f")
    case "$base" in *.bak-*|*.broken*|*-status*) continue ;; esac
    if [[ -f "$f" ]] && ! is_good_jwmrc "$f"; then
      cp -a "$f" "$f.broken-$stamp" 2>/dev/null || true
    fi
    if [[ "$(readlink -f "$src" 2>/dev/null || echo "$src")" != "$(readlink -f "$f" 2>/dev/null || echo "$f")" ]]; then
      cp -a "$src" "$f"
    fi
  done
  chown -R "$U:$U" "$H/.jwmrc" "$H"/.jwmrc-* 2>/dev/null || true
  chown -h "$U:$U" "$H/.jwmrc" 2>/dev/null || true
  restore_tray_conf || true
  # Boot-speed NEVER-AGAIN 2026-12-18: full icon/desktop/fm tree copy on every
  # RESTORE cost ~60–90s (Boot H jwmrc unit 1m26s). Skip when live already seeded.
  _icons_live="$H/.icons/jwm"
  if [[ -d "$_icons_live" ]] && [[ -f "$_icons_live/ps4-lightshot-tray.png" || -f "$_icons_live/ps4-kb-tray.png" ]]; then
    log "RESTORE skip tray-icons (live already seeded)"
  else
    for idir in "$SAFE_HOME/tray-icons" "$HDD/tray-icons" /usr/local/share/ps4-linux-pro/tray-icons; do
      [[ -d "$idir" ]] || continue
      mkdir -p "$H/.icons/jwm" /usr/local/share/icons
      cp -a "$idir"/. "$H/.icons/jwm/" 2>/dev/null || true
      cp -a "$idir"/. /usr/local/share/icons/ 2>/dev/null || true
      chown -R "$U:$U" "$H/.icons/jwm" 2>/dev/null || true
      log "RESTORE tray-icons from $idir"
      break
    done
  fi
  if [[ -f "$H/.config/pcmanfm/default/desktop-items-0.conf" ]]; then
    log "RESTORE skip desktop-ui (live conf present)"
  else
    for ddir in "$SAFE_HOME/desktop-ui" "$HDD/desktop-ui" /usr/local/share/ps4-linux-pro/desktop-ui; do
      [[ -d "$ddir" ]] || continue
      mkdir -p "$H/.config/pcmanfm/default" "$H/.config/libfm"
      [[ -f "$ddir/desktop-items-0.conf" ]] && cp -a "$ddir/desktop-items-0.conf" "$H/.config/pcmanfm/default/"
      [[ -f "$ddir/pcmanfm.conf" ]] && cp -a "$ddir/pcmanfm.conf" "$H/.config/pcmanfm/default/"
      [[ -f "$ddir/libfm.conf" ]] && cp -a "$ddir/libfm.conf" "$H/.config/libfm/libfm.conf"
      chown -R "$U:$U" "$H/.config/pcmanfm" "$H/.config/libfm" 2>/dev/null || true
      log "RESTORE desktop-ui from $ddir"
      break
    done
  fi
  if [[ -d "$H/.local/share/file-manager/actions" ]] \
    && compgen -G "$H/.local/share/file-manager/actions/*" >/dev/null 2>&1; then
    log "RESTORE skip fm-actions (live actions present)"
  else
    for adir in "$SAFE_HOME/file-manager-actions" "$HDD/file-manager-actions" \
                /usr/local/share/ps4-linux-pro/file-manager-actions; do
      [[ -d "$adir" ]] || continue
      mkdir -p "$H/.local/share/file-manager/actions" /usr/local/share/file-manager/actions
      cp -a "$adir"/. "$H/.local/share/file-manager/actions/" 2>/dev/null || true
      cp -a "$adir"/. /usr/local/share/file-manager/actions/ 2>/dev/null || true
      chown -R "$U:$U" "$H/.local/share/file-manager" 2>/dev/null || true
      log "RESTORE fm-actions from $adir"
      break
    done
  fi
  log "OK restored profiles for $U"
  {
    write_status
    echo "action=restored_from_saved_default"
    echo "source=$src"
    echo "tray_conf=$(is_good_tray_conf && echo ok || echo missing)"
  } >"$STATUS_HDD" 2>/dev/null || true
  cp -f "$STATUS_HDD" "$STATUS_TMP" 2>/dev/null || true
  # Early boot (Before=prep): no X yet — skip jwm reload / tray apply (prep/ensure do it)
  if pgrep -x Xorg >/dev/null 2>&1; then
    restart_jwm_if_up
    reapply_tray_after_restore
  else
    log "RESTORE skip jwm/tray reapply (no X yet — prep owns desktop)"
  fi
}

# Boot-speed: any one good profile can heal the others — never full RESTORE+reload
# (~55–90s). Boot C: clock overlay broke main while locales stayed OK.
heal_jwmrcs_from_any_good() {
  local src="" f
  for f in "$H/.jwmrc" "$H"/.jwmrc-en_US "$H"/.jwmrc-uk_UA; do
    [[ -e "$f" ]] || continue
    if is_good_jwmrc "$f"; then
      src=$f
      break
    fi
  done
  [[ -n "$src" ]] || return 1
  is_good_tray_conf || return 1
  for f in "$H/.jwmrc" "$H"/.jwmrc-en_US "$H"/.jwmrc-uk_UA; do
    [[ -e "$f" ]] || continue
    if is_good_jwmrc "$f"; then
      continue
    fi
    cp -a "$src" "$f" 2>/dev/null || continue
    chown "$U:$U" "$f" 2>/dev/null || true
    log "HEAL $f ← $src (no jwm reload)"
  done
  return 0
}
# Compat alias
heal_locale_jwmrcs_from_main() { heal_jwmrcs_from_any_good; }

cmd_check() {
  local bad=0 f
  normalize_reboot_labels_all
  if jwmrc_stamp_matches; then
    log "OK unchanged (stamp)"
    return 0
  fi
  for f in "$H/.jwmrc" "$H"/.jwmrc-en_US "$H"/.jwmrc-uk_UA; do
    [[ -e "$f" ]] || continue
    if is_good_jwmrc "$f"; then
      log "OK $f ($(wc -c <"$f" | tr -d ' ')B) start-menu+tray=valid"
    else
      log "BAD $f ($(wc -c <"$f" 2>/dev/null | tr -d ' ' || echo 0)B) start-menu+tray=invalid"
      bad=1
    fi
  done
  if is_good_tray_conf; then
    log "OK tray.conf height=$(awk -F= '/^height=/{print $2; exit}' "$TRAY_CONF_LIVE")"
  else
    log "BAD tray.conf missing/invalid"
    bad=1
  fi
  write_status >/dev/null || true
  [[ "$bad" -eq 0 ]] && jwmrc_stamp_write
  return "$bad"
}

cmd_install() {
  install -d /usr/local/sbin /usr/local/share/ps4-linux-pro /etc/systemd/system
  self=$(readlink -f "$0" 2>/dev/null || echo "$0")
  dest=$(readlink -f /usr/local/sbin/ps4-jwmrc-failsafe.sh 2>/dev/null || echo /usr/local/sbin/ps4-jwmrc-failsafe.sh)
  if [[ "$self" != "$dest" ]]; then
    install -m755 "$0" /usr/local/sbin/ps4-jwmrc-failsafe.sh
  else
    chmod 755 /usr/local/sbin/ps4-jwmrc-failsafe.sh
  fi
  cp -f /usr/local/sbin/ps4-jwmrc-failsafe.sh "$HDD/ps4-jwmrc-failsafe.sh" 2>/dev/null || true

  cat >/usr/local/sbin/ps4-jwmrc-safe-sed.sh <<'EOF'
#!/usr/bin/env bash
# Source me:  source /usr/local/sbin/ps4-jwmrc-safe-sed.sh
# safe_block_delete FILE 'PS4-FOO'  — only if BEGIN and END both exist
safe_block_delete() {
  local f=$1 name=$2
  [[ -f "$f" ]] || return 0
  local b="<!-- ${name}-BEGIN -->" e="<!-- ${name}-END -->"
  grep -qF "$b" "$f" || return 0
  if ! grep -qF "$e" "$f"; then
    echo "ps4-jwmrc-safe-sed: SKIP delete $name in $f (BEGIN without END — would truncate)" >&2
    return 0
  fi
  python3 - "$f" "$b" "$e" <<'PY' || true
import sys
path, begin, end = sys.argv[1], sys.argv[2], sys.argv[3]
text = open(path, encoding="utf-8", errors="replace").read()
out = []
i = 0
while True:
    a = text.find(begin, i)
    if a < 0:
        out.append(text[i:])
        break
    out.append(text[i:a])
    b = text.find(end, a)
    if b < 0:
        out.append(text[a:])
        break
    i = b + len(end)
open(path, "w", encoding="utf-8").write("".join(out))
PY
}

jwmrc_guard_after() {
  local f=$1
  [[ -f "$f" ]] || return 0
  if ! /usr/local/sbin/ps4-jwmrc-failsafe.sh check >/dev/null 2>&1; then
    echo "ps4-jwmrc-safe-sed: start menu invalid after patch — restoring default" >&2
    /usr/local/sbin/ps4-jwmrc-failsafe.sh >/dev/null 2>&1 || true
  fi
}
EOF
  chmod 755 /usr/local/sbin/ps4-jwmrc-safe-sed.sh

  # Not WantedBy=multi-user and not Before=desktop-prep. That unit blocked
  # prep for ~18s; desktop-pre runs the one check before X.
  cat >/etc/systemd/system/ps4-jwmrc-failsafe.service <<'EOF'
[Unit]
Description=PS4 JWM start-menu failsafe (manual; not on the boot critical path)
DefaultDependencies=no
After=local-fs.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ps4-jwmrc-failsafe.sh psxita
RemainAfterExit=yes
EOF

  cat >/etc/systemd/system/ps4-jwmrc-failsafe-after-prep.service <<'EOF'
[Unit]
Description=PS4 JWM start-menu failsafe (optional; after polish — NOT on critical path)
After=ps4-desktop-polish.service
# Boot-speed 2026-12-18: do not WantedBy multi-user by default (blocked graphical behind prep).

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ps4-jwmrc-failsafe.sh psxita
RemainAfterExit=yes
EOF

  systemctl daemon-reload
  systemctl disable ps4-jwmrc-failsafe.service 2>/dev/null || true
  rm -f /etc/systemd/system/multi-user.target.wants/ps4-jwmrc-failsafe.service 2>/dev/null || true
  systemctl disable ps4-jwmrc-failsafe-after-prep.service 2>/dev/null || true
  rm -f /etc/systemd/system/multi-user.target.wants/ps4-jwmrc-failsafe-after-prep.service 2>/dev/null || true

  # Seed / refresh saved default if current is good
  if is_good_jwmrc "$H/.jwmrc" && is_good_tray_conf; then
    snapshot_good || true
  else
    restore_all || true
  fi
  log "installed failsafe units + start-menu/tray status"
}

case "$CMD" in
  install) cmd_install ;;
  check) cmd_check ;;
  status) write_status ;;
  snapshot) snapshot_good; write_status >/dev/null || true ;;
  *)
    # Always rename legacy power label first (even when stamp short-circuits).
    normalize_reboot_labels_all
    if jwmrc_stamp_matches; then
      log "OK unchanged (stamp)"
      exit 0
    fi
    if ! cmd_check; then
      # Prefer cheap copy from any good profile (main or locale) — no RESTORE/reload
      if heal_jwmrcs_from_any_good && cmd_check; then
        snapshot_good >/dev/null || true
        exit 0
      fi
      restore_all
    else
      # Boot-speed: skip re-snapshot every boot when live already matches saved default
      if [[ -f "$H/.jwmrc" && -f "$SAFE_HOME/.jwmrc" ]] \
        && cmp -s "$H/.jwmrc" "$SAFE_HOME/.jwmrc" 2>/dev/null; then
        :
      else
        snapshot_good >/dev/null || true
      fi
    fi
    ;;
esac
