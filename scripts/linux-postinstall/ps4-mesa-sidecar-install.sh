#!/usr/bin/env bash
# Install the prebuilt Gladius RADV sidecar into /opt/mesa-ps4-patched.
# File extract only — never compile Mesa on the console, never touch system
# Mesa, never put sidecar libs on Xorg / LD_LIBRARY_PATH globally.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

PREFIX="${PREFIX:-/opt/mesa-ps4-patched}"
STAMP="$PREFIX/.ps4-sidecar-stamp"
TAR=
for c in \
  /ps4hdd/system/boot/mesa-ps4-patched.tar.gz \
  /data/linux/boot/mesa-ps4-patched.tar.gz \
  /user/system/boot/mesa-ps4-patched.tar.gz
 do
  [[ -f "$c" && -r "$c" ]] && TAR=$c && break
done

if [[ -z "$TAR" ]]; then
  echo "ps4-mesa-sidecar-install: no mesa-ps4-patched.tar.gz on HDD — skip"
  exit 0
fi

want=$(cksum "$TAR" | awk '{print $1"-"$2}')
have=
[[ -f "$STAMP" ]] && have=$(cat "$STAMP" 2>/dev/null || true)
if [[ -f "$PREFIX/lib/libvulkan_radeon.so" || -f "$PREFIX/lib64/libvulkan_radeon.so" ]]; then
  if [[ "$have" == "$want" ]]; then
    echo "ps4-mesa-sidecar-install: already installed ($PREFIX)"
    exit 0
  fi
fi

echo "ps4-mesa-sidecar-install: extract $TAR -> $PREFIX"
tmpdir=$(mktemp -d /tmp/mesa-ps4-sidecar.XXXXXX)
trap 'rm -rf "$tmpdir"' EXIT
tar -xzf "$TAR" -C "$tmpdir"
src=
if [[ -d "$tmpdir/mesa-ps4-patched" ]]; then
  src="$tmpdir/mesa-ps4-patched"
elif [[ -f "$tmpdir/lib/libvulkan_radeon.so" || -f "$tmpdir/lib64/libvulkan_radeon.so" ]]; then
  src="$tmpdir"
else
  echo "ps4-mesa-sidecar-install: tarball layout unexpected" >&2
  exit 1
fi

rm -rf "$PREFIX"
mkdir -p "$(dirname "$PREFIX")"
cp -a "$src" "$PREFIX"

ICD_DIR="$PREFIX/share/vulkan/icd.d"
mkdir -p "$ICD_DIR"
LIB=
[[ -f "$PREFIX/lib/libvulkan_radeon.so" ]] && LIB="$PREFIX/lib/libvulkan_radeon.so"
[[ -z "$LIB" && -f "$PREFIX/lib64/libvulkan_radeon.so" ]] && LIB="$PREFIX/lib64/libvulkan_radeon.so"
[[ -n "$LIB" ]] || { echo "ps4-mesa-sidecar-install: libvulkan_radeon.so missing after extract" >&2; exit 1; }
cat >"$ICD_DIR/radeon_icd.x86_64.json" <<EOF
{
    "file_format_version": "1.0.0",
    "ICD": {
        "library_path": "$LIB",
        "api_version": "1.2.0"
    }
}
EOF
printf '%s\n' "$want" >"$STAMP"
echo "ps4-mesa-sidecar-install: ready $LIB"
echo "Wow launcher only — do not export this into Xorg."
