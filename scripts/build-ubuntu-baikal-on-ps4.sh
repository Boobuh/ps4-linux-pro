#!/usr/bin/env bash
# Mac driver: upload noble cloud + native builder to PS4, run new_slot Ubuntu build,
# fetch ubuntu.tar.xz back for sync tooling.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${1:-psxita@10.0.1.11}"
GB="${2:-50}"
SSH_KEY="${PS4_SSH_KEY:-$HOME/.ssh/ps4_linux_ed25519}"
CLOUD_LOCAL="${ROOT}/downloads/ps4-linux-baikal/ubuntu-cloud-work/noble-root.tar.xz"
OUT_LOCAL="${ROOT}/downloads/ps4-linux-baikal/ubuntu.tar.xz"
REMOTE_WORK=/ps4hdd/system/boot/ubuntu-build
BUILDER=scripts/linux-postinstall/ps4-native-ubuntu-rootfs-build.sh

SSH=(ssh -i "$SSH_KEY" -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no "$HOST")
SCP=(scp -i "$SSH_KEY" -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no)

[[ -f "$CLOUD_LOCAL" ]] || { echo "missing $CLOUD_LOCAL"; exit 1; }
[[ -f "$ROOT/$BUILDER" ]] || { echo "missing $BUILDER"; exit 1; }

echo "=== prepare remote dirs ==="
"${SSH[@]}" "sudo mkdir -p $REMOTE_WORK /ps4hdd/home /ps4hdd/system/boot && sudo chmod 777 $REMOTE_WORK"

LOCAL_SZ=$(stat -f%z "$CLOUD_LOCAL")
REMOTE_SZ=$("${SSH[@]}" "stat -c%s $REMOTE_WORK/noble-root.tar.xz 2>/dev/null || echo 0")
if [[ "$REMOTE_SZ" != "$LOCAL_SZ" ]]; then
  echo "=== upload noble-root.tar.xz ($LOCAL_SZ bytes) ==="
  "${SCP[@]}" "$CLOUD_LOCAL" "${HOST}:/tmp/noble-root.tar.xz"
  "${SSH[@]}" "sudo mv /tmp/noble-root.tar.xz $REMOTE_WORK/noble-root.tar.xz && sudo chmod 644 $REMOTE_WORK/noble-root.tar.xz"
else
  echo "=== cloud image already on console ($REMOTE_SZ B) ==="
fi

echo "=== stage helpers ==="
for f in \
  "$BUILDER" \
  scripts/linux-postinstall/ubuntu-baikal-firstboot-ps4.sh \
  scripts/linux-postinstall/ps4-linux-slot.sh \
  downloads/ps4-linux-baikal/overlays/bin/install-HDD.sh
do
  base=$(basename "$f")
  "${SCP[@]}" "$ROOT/$f" "${HOST}:/tmp/$base"
  "${SSH[@]}" "sudo mv /tmp/$base /ps4hdd/system/boot/$base && sudo chmod 755 /ps4hdd/system/boot/$base"
done

echo "=== run native build + new_slot (GB=$GB) ==="
"${SSH[@]}" "sudo bash /ps4hdd/system/boot/ps4-native-ubuntu-rootfs-build.sh $GB"

echo "=== fetch ubuntu.tar.xz ==="
"${SSH[@]}" "sudo cp -f /ps4hdd/system/boot/ubuntu.tar.xz /tmp/ubuntu.tar.xz && sudo cp -f /ps4hdd/system/boot/ubuntu.tar.xz.sha256 /tmp/ubuntu.tar.xz.sha256 && sudo chmod 644 /tmp/ubuntu.tar.xz /tmp/ubuntu.tar.xz.sha256 && sudo chown psxita:psxita /tmp/ubuntu.tar.xz /tmp/ubuntu.tar.xz.sha256"
mkdir -p "$(dirname "$OUT_LOCAL")"
"${SCP[@]}" "${HOST}:/tmp/ubuntu.tar.xz" "$OUT_LOCAL"
"${SCP[@]}" "${HOST}:/tmp/ubuntu.tar.xz.sha256" "${OUT_LOCAL}.sha256"
BYTES=$(stat -f%z "$OUT_LOCAL")
SHA=$(cat "${OUT_LOCAL}.sha256")
cat >"${OUT_LOCAL}.meta.txt" <<META
distro=ubuntu
suite=noble
desktop=xfce
method=ps4-native-cloud
bytes=$BYTES
sha256=$SHA
user=ps4linux
password=ps4linux
notes=Built on PS4 amd64 from noble cloud; Baikal neocine Mesa caveats apply
META
ls -lh "$OUT_LOCAL"
echo "ALL_OK bytes=$BYTES sha=$SHA"
