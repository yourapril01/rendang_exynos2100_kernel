#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
#
# Pack a flashable Samsung boot.img for Exynos 9810 from a built kernel tree.
#
#   scripts/make-bootimg.sh <objtree> <dtb> <output-dir>
#
# The DTB must be the first-boot variant: the packer reads its model_info
# properties to fill the DTBH selection table.

set -eu

objtree=${1:?usage: make-bootimg.sh <objtree> <dtb> <output-dir>}
dtb=${2:?}
outdir=${3:?}

srctree=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
packer="$srctree/scripts/samsung_bootimg.py"
image="$objtree/arch/arm64/boot/Image"
ramdisk="$objtree/usr/initramfs_data.cpio"

cmdline="earlycon=exynos4210,0x10440000 console=ttySAC0,115200n8 rdinit=/init ignore_loglevel keep_bootcon maxcpus=1 panic=10"

for f in "$packer" "$image" "$dtb" "$ramdisk"; do
	[ -f "$f" ] || { echo "make-bootimg: missing $f" >&2; exit 1; }
done

# The header addresses are legacy fields, not physical addresses, so the limit
# is the BOOT partition: 57671680 bytes in Lineage's exynos9810-common. Keep one
# page of slack for the bootloader.
partition=57671680
limit=$((partition - 2048))

ksize=$(wc -c < "$image")
[ "$ksize" -le "$limit" ] || {
	echo "make-bootimg: Image alone is $ksize bytes, BOOT partition is $partition" >&2
	exit 1
}

# A cpio built before the busybox was fetched still packs, but the first boot
# has no shell.
busybox="$srctree/initramfs/crownlte/bin/busybox"
[ -x "$busybox" ] || {
	echo "make-bootimg: run scripts/fetch-initramfs-busybox.sh first" >&2
	exit 1
}
[ "$ramdisk" -nt "$busybox" ] || {
	echo "make-bootimg: $ramdisk predates the initramfs busybox, rebuild Image" >&2
	exit 1
}

mkdir -p "$outdir"

python3 "$packer" dtbh --pagesize 2048 -o "$outdir/dtbh.img" "$dtb"
python3 "$packer" bundle --pagesize 2048 --kernel "$image" \
	--dt "$outdir/dtbh.img" -o "$outdir/Image.samsung"
python3 "$packer" --kernel "$outdir/Image.samsung" --ramdisk "$ramdisk" \
	--pagesize 2048 --base 0x10000000 --kernel_offset 0x8000 \
	--ramdisk_offset 0x1000000 --second_offset 0xf00000 --tags_offset 0x100 \
	--board crownlte --cmdline "$cmdline" -o "$outdir/boot.img" --id

python3 "$packer" inspect "$outdir/Image.samsung" > "$outdir/dtbh.json"

size=$(wc -c < "$outdir/boot.img")
[ "$size" -le "$limit" ] || {
	rm -f "$outdir/boot.img" "$outdir/Image.samsung"
	echo "make-bootimg: boot.img is $size bytes, BOOT partition is $partition" >&2
	exit 1
}
echo "make-bootimg: wrote $outdir/boot.img"
