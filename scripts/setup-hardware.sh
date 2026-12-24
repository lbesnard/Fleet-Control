#!/usr/bin/env bash
# Write nixos/hosts/<HOST>/hardware.nix for the machine you are on.
#
#   scripts/setup-hardware.sh [HOST]     HOST can be left out while there is only one in nixos/hosts/
#
# Run it on the new server, right after the plain NixOS install, from your clone of this repo.
# Only the system disk may be mounted: whatever is mounted now ends up required at every boot.
set -euo pipefail
die() { echo "error: $*" >&2; exit 1; }

repo=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
case "${1:-}" in -h | --help) sed -n '2,7p' "$0"; exit 0 ;; esac

hosts=$(cd "$repo/nixos/hosts" && for d in */; do echo "${d%/}"; done)
host=${1:-$hosts}
[ "$(wc -w <<<"$host")" = 1 ] || die "which server? one of: ${hosts//$'\n'/ }"
[ -d "$repo/nixos/hosts/$host" ] || die "no nixos/hosts/$host. Known: ${hosts//$'\n'/ }"

command -v nixos-generate-config >/dev/null || die "run this on the NixOS server itself"
[ -d "${EFI_DIR:-/sys/firmware/efi}" ] || die "not booted in UEFI mode, which this config needs (systemd-boot). Change it in the BIOS and reinstall."

out=$repo/nixos/hosts/$host/hardware.nix
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
# shellcheck disable=SC2024 # the temp file is ours, only the generator needs root
sudo nixos-generate-config --show-hardware-config >"$tmp"

grep -q 'fileSystems."/"' "$tmp" || die "no root filesystem found, $out left alone"
extra=$(grep -oE 'fileSystems\."/(mnt|media|run/media)[^"]*"' "$tmp" || true)
[ -z "$extra" ] || die "unmount these first, they would be required at every boot:"$'\n'"$extra"

if [ -f "$out" ] && ! grep -q PLACEHOLDER "$out" && ! cmp -s "$tmp" "$out"; then
  diff -u "$out" "$tmp" || true
  read -rp "Replace the existing $out? [y/N] " reply
  [[ $reply =~ ^[Yy] ]] || { echo "left alone"; exit 0; }
fi
install -m 644 "$tmp" "$out"
git -C "$repo" add "$out" # a flake ignores files that git doesn't know

echo "wrote $out:"
grep -E 'fileSystems\.|swapDevices|device = |hostPlatform|kvm-' "$out"
cat <<EOF

Next, build it (changes nothing yet):
  NIX_CONFIG='experimental-features = nix-command flakes' nixos-rebuild build --flake "$repo#$host"
Then commit the file.
EOF
