#!/usr/bin/env bash
# Pull the newest Orbis Capture Gallery still for PS4 Linux (CSTP00003).
# Tries Linux SSH first (/ps4hdd/…), then GoldHEN FTP — whichever is up.
#
# Usage:
#   bash scripts/ps4-orbis-capture-pull.sh
#   bash scripts/ps4-orbis-capture-pull.sh --host 10.0.1.11
#   bash scripts/ps4-orbis-capture-pull.sh --via ssh|ftp|auto
#   PS4_HOST=10.0.1.7 PS4_PORT=2121 bash scripts/ps4-orbis-capture-pull.sh
#
# Writes:
#   tmp/orbis-shots/<YYYYMMDD_HHMMSS>.jpg
#   tmp/ps4-orbis-screenshot-latest.png   (default --out)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${PS4_HOST:-10.0.1.11}"
PORT="${PS4_PORT:-2121}"
TITLE="${PS4_CAPTURE_TITLE:-CSTP00003}"
OUT="$ROOT/tmp/ps4-orbis-screenshot-latest.png"
KEEP=8
VIA=auto
SSH_USER="${PS4_SSH_USER:-psxita}"
SSH_KEY="${PS4_SSH_KEY:-$HOME/.ssh/ps4_linux_ed25519}"

while [[ $# -gt 0 ]]; do
  case "$1" in
  --host) HOST="$2"; shift 2 ;;
  --port) PORT="$2"; shift 2 ;;
  --title) TITLE="$2"; shift 2 ;;
  --out) OUT="$2"; shift 2 ;;
  --keep) KEEP="$2"; shift 2 ;;
  --via) VIA="$2"; shift 2 ;;
  --ssh-user) SSH_USER="$2"; shift 2 ;;
  --ssh-key) SSH_KEY="$2"; shift 2 ;;
  -h|--help)
    sed -n '2,18p' "$0"
    exit 0
    ;;
  *)
    echo "unknown arg: $1" >&2
    exit 2
    ;;
  esac
done

mkdir -p "$ROOT/tmp/orbis-shots"
case "$OUT" in
/*) ;;
*) OUT="$ROOT/$OUT" ;;
esac

ssh_base=(ssh -o BatchMode=yes -o ConnectTimeout=6 -o StrictHostKeyChecking=accept-new)
[[ -f "$SSH_KEY" ]] && ssh_base+=(-i "$SSH_KEY")
ssh_base+=("${SSH_USER}@${HOST}")

scp_base=(scp -o BatchMode=yes -o ConnectTimeout=6 -o StrictHostKeyChecking=accept-new)
[[ -f "$SSH_KEY" ]] && scp_base+=(-i "$SSH_KEY")

# Remote Capture Gallery roots (Linux: Orbis UFS is /ps4hdd — photo lives at /ps4hdd/av_contents)
REMOTE_BASES=(
  "/ps4hdd/av_contents/photo/NPXS20001/${TITLE}"
  "/ps4hdd/user/av_contents/photo/NPXS20001/${TITLE}"
  "/ps4hdd/av_contents/photo/${TITLE}"
  "/user/av_contents/photo/NPXS20001/${TITLE}"
)

finalize_out() {
  local src="$1"
  [[ -f "$src" ]] || return 1
  if [[ "$OUT" == *.png ]] && [[ "$src" != *.png ]]; then
    if command -v sips >/dev/null 2>&1; then
      sips -s format png "$src" --out "$OUT" >/dev/null 2>&1 || cp -f "$src" "$OUT"
    elif command -v python3 >/dev/null 2>&1; then
      python3 - "$src" "$OUT" <<'PY' 2>/dev/null || cp -f "$src" "$OUT"
import sys
try:
    from PIL import Image
    Image.open(sys.argv[1]).convert("RGB").save(sys.argv[2], "PNG")
except Exception:
    import shutil
    shutil.copy2(sys.argv[1], sys.argv[2])
PY
    else
      cp -f "$src" "$OUT"
    fi
  else
    cp -f "$src" "$OUT"
  fi
  echo "Latest link: $OUT ($(wc -c <"$OUT" | tr -d ' ') B)"
  # prune archives (never fail the pull)
  local n=0 f
  # shellcheck disable=SC2012
  while IFS= read -r f; do
    n=$((n + 1))
    [[ "$n" -le "$KEEP" ]] && continue
    rm -f -- "$f" || true
  done < <(ls -t "$ROOT"/tmp/orbis-shots/*.{jpg,JPG,jpeg,png,PNG} 2>/dev/null || true)
  return 0
}

pull_via_ssh() {
  echo "Trying SSH ${SSH_USER}@${HOST} …"
  if ! "${ssh_base[@]}" 'echo ok' >/dev/null 2>&1; then
    echo "SSH unreachable" >&2
    return 1
  fi
  local remote_list remote_file local_arch name
  remote_list=$(
    "${ssh_base[@]}" "env TITLE=$(printf '%q' "$TITLE") bash -s" <<'REMOTE' || true
set -e
: "${TITLE:?}"
for base in \
  "/ps4hdd/av_contents/photo/NPXS20001/${TITLE}" \
  "/ps4hdd/user/av_contents/photo/NPXS20001/${TITLE}" \
  "/ps4hdd/av_contents/photo/${TITLE}" \
  "/user/av_contents/photo/NPXS20001/${TITLE}"
do
  [ -d "$base" ] || continue
  find "$base" -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \) 2>/dev/null \
    | awk -F/ '{
        n=$NF
        if (match(n, /^[0-9]{8}_[0-9]{6}/)) key=substr(n,1,15)
        else key="00000000_000000"
        print key "\t" $0
      }' | sort -r | head -1 | cut -f2-
  exit 0
done
exit 2
REMOTE
  ) || true

  if [[ -z "${remote_list:-}" ]]; then
    echo "SSH: no Capture Gallery stills for $TITLE under /ps4hdd/av_contents/…" >&2
    return 1
  fi
  remote_file=$remote_list
  name=$(basename "$remote_file")
  # Prefer Orbis timestamp in filename for archive name
  if [[ "$name" =~ ^([0-9]{8}_[0-9]{6}) ]]; then
    local_arch="$ROOT/tmp/orbis-shots/${BASH_REMATCH[1]}.${name##*.}"
  else
    local_arch="$ROOT/tmp/orbis-shots/${name}"
  fi
  echo "SSH latest: $remote_file"
  "${scp_base[@]}" "${SSH_USER}@${HOST}:${remote_file}" "$local_arch"
  echo "Saved archive: $local_arch ($(wc -c <"$local_arch" | tr -d ' ') B) [via ssh]"
  finalize_out "$local_arch"
}

pull_via_ftp() {
  echo "Trying GoldHEN FTP ${HOST}:${PORT} …"
  export PS4_ORBIS_HOST="$HOST" PS4_ORBIS_PORT="$PORT" PS4_ORBIS_TITLE="$TITLE"
  export PS4_ORBIS_OUT="$OUT" PS4_ORBIS_ARCHIVE="$ROOT/tmp/orbis-shots" PS4_ORBIS_KEEP="$KEEP"
  python3 <<'PY'
import ftplib, os, re, sys, shutil
from datetime import datetime

host = os.environ["PS4_ORBIS_HOST"]
port = int(os.environ["PS4_ORBIS_PORT"])
title = os.environ["PS4_ORBIS_TITLE"]
out_path = os.environ["PS4_ORBIS_OUT"]
archive = os.environ["PS4_ORBIS_ARCHIVE"]
keep = int(os.environ.get("PS4_ORBIS_KEEP", "8"))

bases = [
    f"user/av_contents/photo/NPXS20001/{title}",
    f"user/av_contents/photo/{title}",
]

ftp = ftplib.FTP()
try:
    ftp.connect(host, port, timeout=12)
    ftp.login()
    ftp.set_pasv(True)
except Exception as e:
    print(f"FTP connect failed {host}:{port} — {e}", file=sys.stderr)
    sys.exit(1)

def cwd(path: str) -> None:
    ftp.cwd("/")
    for p in path.split("/"):
        if p:
            ftp.cwd(p)

def list_detail(path: str):
    cwd(path)
    lines = []
    ftp.retrlines("LIST", lines.append)
    return lines

name_re = re.compile(r"\s(\S+\.(?:jpg|JPG|jpeg|JPEG|png|PNG))$")
found = []

base_used = None
for BASE in bases:
    try:
        buckets = list_detail(BASE)
        base_used = BASE
        break
    except Exception as e:
        print(f"LIST skip {BASE}: {e}", file=sys.stderr)
        continue
else:
    print("FTP: no Capture Gallery path found", file=sys.stderr)
    ftp.quit()
    sys.exit(2)

assert base_used is not None
for bline in buckets:
    parts = bline.split()
    if not parts:
        continue
    bname = parts[-1]
    if bname in (".", ".."):
        continue
    bpath = f"{base_used}/{bname}"
    try:
        lines = list_detail(bpath)
    except Exception:
        m = name_re.search(bline)
        if m:
            found.append((m.group(1), base_used, m.group(1)))
        continue
    for line in lines:
        m = name_re.search(line)
        if not m:
            continue
        fname = m.group(1)
        tm = re.match(r"(\d{8})_(\d{6})", fname)
        if tm:
            sort_key = tm.group(1) + "_" + tm.group(2)
        else:
            sort_key = fname
        found.append((sort_key, bpath, fname))

if not found:
    print(f"FTP: no stills under {base_used}", file=sys.stderr)
    ftp.quit()
    sys.exit(3)

found.sort(key=lambda x: x[0], reverse=True)
sort_key, bpath, fname = found[0]
print(f"FTP latest: {bpath}/{fname}")
ext = os.path.splitext(fname)[1].lower() or ".jpg"
arch_path = os.path.join(archive, f"{sort_key}{ext}")
cwd(bpath)
with open(arch_path, "wb") as f:
    ftp.retrbinary(f"RETR {fname}", f.write)
ftp.quit()
print(f"Saved archive: {arch_path} ({os.path.getsize(arch_path)} B) [via ftp]")

os.makedirs(os.path.dirname(out_path) or ".", exist_ok=True)
if out_path.lower().endswith(".png") and not arch_path.lower().endswith(".png"):
    converted = False
    if shutil.which("sips"):
        import subprocess
        r = subprocess.run(["sips", "-s", "format", "png", arch_path, "--out", out_path], capture_output=True)
        converted = r.returncode == 0 and os.path.isfile(out_path)
    if not converted:
        try:
            from PIL import Image
            Image.open(arch_path).convert("RGB").save(out_path, "PNG")
            converted = True
        except Exception:
            pass
    if not converted:
        shutil.copy2(arch_path, out_path)
else:
    shutil.copy2(arch_path, out_path)
print(f"Latest link: {out_path} ({os.path.getsize(out_path)} B)")

archives = sorted(
    [os.path.join(archive, n) for n in os.listdir(archive)
     if n.lower().endswith((".jpg", ".jpeg", ".png"))],
    key=lambda p: os.path.getmtime(p),
    reverse=True,
)
for old in archives[keep:]:
    try:
        os.remove(old)
    except OSError:
        pass
PY
}

ok=0
case "$VIA" in
auto)
  if pull_via_ssh; then ok=1
  elif pull_via_ftp; then ok=1
  fi
  ;;
ssh)
  pull_via_ssh && ok=1
  ;;
ftp)
  pull_via_ftp && ok=1
  ;;
*)
  echo "bad --via $VIA (use auto|ssh|ftp)" >&2
  exit 2
  ;;
esac

if [[ "$ok" != 1 ]]; then
  echo "FAILED: neither SSH nor FTP yielded a Capture Gallery still for $TITLE @ $HOST" >&2
  echo "Need: Linux SSH (psxita) with /ps4hdd mounted, OR Orbis GoldHEN FTP :$PORT" >&2
  exit 1
fi

echo "OK — Orbis Capture Gallery still ready"
