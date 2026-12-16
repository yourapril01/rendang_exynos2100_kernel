#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
#
# Install the static aarch64 busybox used by the crownlte first-boot
# initramfs.  The download location and both digests live in
# initramfs/busybox.sha256 so there is one place to update.

set -eu

srctree=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
spec="$srctree/initramfs/busybox.sha256"
dest="$srctree/initramfs/crownlte/bin/busybox"

[ -f "$spec" ] || { echo "fetch-busybox: missing $spec" >&2; exit 1; }

# The spec is data, not shell.
spec_value() {
	sed -n "s/^$1=//p" "$spec" | tail -n 1
}

busybox_url=$(spec_value busybox_url)
busybox_apk_sha256=$(spec_value busybox_apk_sha256)
busybox_bin_sha256=$(spec_value busybox_bin_sha256)
[ -n "$busybox_url" ] && [ -n "$busybox_apk_sha256" ] && [ -n "$busybox_bin_sha256" ] || {
	echo "fetch-busybox: $spec is incomplete" >&2; exit 1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

curl -fsSL "$busybox_url" -o "$tmp/busybox.apk"
echo "$busybox_apk_sha256  $tmp/busybox.apk" | sha256sum -c -
tar -C "$tmp" -xzf "$tmp/busybox.apk" bin/busybox.static
echo "$busybox_bin_sha256  $tmp/bin/busybox.static" | sha256sum -c -

mkdir -p "$(dirname -- "$dest")"
install -m 0755 "$tmp/bin/busybox.static" "$dest"
echo "fetch-busybox: installed $dest"
