Samsung boot image packer for Exynos 9810
=========================================

`scripts/samsung_bootimg.py` builds the legacy Samsung Android boot image and
the DTBH v2 table the Exynos 9810 bootloader expects. It uses Python 3 and the
standard library only: no `hardware/samsung/mkbootimg.mk`, `dtbhtoolExynos`,
`libfdt` or Android `mkbootimg.py --dt` extension is involved.

Packing a boot image
--------------------

`scripts/make-bootimg.sh <objtree> <dtb> <output-dir>` runs the whole sequence
against a built kernel tree:

```sh
make O=out ARCH=arm64 exynos9810-crownlte_defconfig
scripts/config --file out/.config --set-str INITRAMFS_SOURCE "$PWD/initramfs/crownlte"
make O=out ARCH=arm64 olddefconfig
bash scripts/fetch-initramfs-busybox.sh
make O=out ARCH=arm64 Image dtbs
bash scripts/make-bootimg.sh "$PWD/out" \
	"$PWD/out/arch/arm64/boot/dts/exynos/exynos9810-crownlte-firstboot.dtb" \
	"$PWD/out/bootimg"
```

`INITRAMFS_SOURCE` is resolved against the object tree, which is why the
command above overrides it with an absolute path; the value in the defconfig
is relative and only resolves for an in-tree build.

The script packs three files into `<output-dir>`: `dtbh.img` (the DTBH v2
table for the given device tree), `Image.samsung` (kernel plus DTBH, see
below), and `boot.img`. It also writes `dtbh.json` with the identity table it
read back from the container. It refuses to write a `boot.img` larger than the
BOOT partition, or to pack an initramfs that has no `bin/busybox` or predates
the busybox the fetch script installed.

Boot image layout
-----------------

One 2048-byte page carries the legacy `ANDROID!` header, followed by the
page-aligned kernel, ramdisk, optional second stage and DTBH image, then the
`SEANDROIDENFORCE` trailer. The header is
`<8s10I16s512s32s1024s>`: magic, kernel/ramdisk/second sizes and addresses,
tags address, page size, the DTBH byte size, the OS version, a 16-byte board
name, the kernel command line, the SHA-1 image ID and the extra command line.
The 32-bit field at offset 40 is the DTBH size, not a modern header-version
field, so the packer only accepts `--header_version 0`.

`make-bootimg.sh` uses base `0x10000000`, kernel `+0x8000`, ramdisk
`+0x1000000`, second stage `+0xf00000` and tags `+0x100`, with 2048-byte
pages. The command line is defined once in the script and must match
`/chosen/bootargs` in the device tree.

Those header addresses are legacy Samsung fields, not physical addresses, so
they do not bound the kernel size. The limit is the BOOT partition,
57671680 bytes in Lineage's `exynos9810-common`; the script refuses to write a
`boot.img` larger than that minus one page of slack, and the CI verifier
checks the finished image against the same number.

The SHA-1 image ID covers each component and its little-endian size, with a
zero size for an absent second stage.

DTBH v2
-------

The bootloader selects a device tree by platform, subtype, chip and hardware
revision. `dtb_identity()` reads those values from the `model_info-*`
properties of the DTB, so the device tree passed to `make-bootimg.sh` must
carry `model_info-chip`, `model_info-platform`, `model_info-subtype`,
`model_info-hw_rev` and `model_info-hw_rev_end`. The table is a 12-byte
header, one 32-byte entry per device tree and a 4-byte terminator; the DTB
payloads follow page-aligned.

`Image.samsung` is a build container, not a flashable image. Its 64-byte
header is `<8sIIQQ32s>`: magic `S9810B01`, version 1, page size, kernel
length, DTBH length and the SHA-256 of the payload. The raw kernel and the
DTBH image follow immediately; the packer validates the header and strips it
before writing `boot.img`.

The standalone modes are also usable on their own:

```sh
python3 scripts/samsung_bootimg.py dtbh --pagesize 2048 \
	-o out/dtbh.img out/arch/arm64/boot/dts/exynos/exynos9810-crownlte-firstboot.dtb

python3 scripts/samsung_bootimg.py bundle --pagesize 2048 \
	--kernel out/arch/arm64/boot/Image --dt out/dtbh.img \
	-o out/Image.samsung

python3 scripts/samsung_bootimg.py inspect out/Image.samsung
```

The boot-image mode accepts `--kernel`, `--ramdisk`, `--second`, `--dt`,
`--base`, `--kernel_offset`, `--ramdisk_offset`, `--second_offset`,
`--tags_offset`, `--pagesize`, `--board`, `--cmdline`, `--os_version`,
`--os_patch_level`, `--id` and `-o`. Unknown arguments, modern header
versions, malformed metadata and inconsistent page sizes fail instead of
being ignored, and output is validated before it is written.

The format follows the [Lineage Samsung build
rule](https://github.com/LineageOS/android_hardware_samsung/blob/860f771719eca3188897287cbfea653afa419f47/mkbootimg.mk)
and the [legacy DTBH
implementation](https://github.com/LineageOS/android_hardware_samsung/blob/lineage-18.1/dtbhtool/dtbimg.c).
The device uses DTBH v2 platform `0x50a6` and subtype `0x217584da`.

Tests
-----

```sh
python3 scripts/test_samsung_bootimg.py
```

Twenty tests run without external tools. Three optional integration tests run
when the matching tool is available:

- `SAMSUNG_REFERENCE_DTBHTOOL`: executable path to the old `dtbhtoolExynos`;
  the test compares its output with the table built here.
- `SAMSUNG_REFERENCE_MKBOOTIMG`: Python source path to the old patched
  `mkbootimg.py`, with its import dependencies available.
- `SAMSUNG_RELEASETOOLS_COMMON`: path to Android releasetools `common.py`.
  The test extracts its `_BuildBootableImage` function and runs it with this
  packer in place of `mkbootimg` for both boot and recovery.

Licensing
---------

The packer and its tests are licensed under the Apache License 2.0; see
`scripts/samsung_bootimg.LICENSE`.
