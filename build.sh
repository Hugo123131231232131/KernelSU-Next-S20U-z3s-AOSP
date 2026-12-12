#!/usr/bin/env bash
# Build kernel S20 Ultra Exynos (z3s) + KernelSU Next. Host: Ubuntu 24.04
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="${WORK:-$PWD/work}"
KERNEL_BRANCH="${KERNEL_BRANCH:-sixteen-qpr2}"
KSUN_REF="${KSUN_REF:-e5f5ec99}"   # branch legacy KernelSU Next

mkdir -p "$WORK" && cd "$WORK"
[ -d kernel ] || git clone --depth 1 -b "$KERNEL_BRANCH" \
  https://github.com/Exynos9830-Development/kernel_samsung_universal9830 kernel
cd kernel

# KernelSU Next (clone penuh: nomor versi dihitung dari riwayat git)
[ -d KernelSU-Next ] || git clone -b legacy https://github.com/KernelSU-Next/KernelSU-Next
git -C KernelSU-Next checkout -q "$KSUN_REF"
ln -sfn ../KernelSU-Next/kernel drivers/kernelsu
grep -q 'kernelsu/' drivers/Makefile || printf '\nobj-$(CONFIG_KSU) += kernelsu/\n' >> drivers/Makefile
grep -q 'drivers/kernelsu/Kconfig' drivers/Kconfig || \
  sed -i '/^endmenu/i source "drivers/kernelsu/Kconfig"' drivers/Kconfig
python3 "$HERE/apply_hooks.py"

M=(O=out ARCH=arm64 LLVM=1 LLVM_IAS=1 CC=clang LD=ld.lld AR=llvm-ar NM=llvm-nm
   OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump STRIP=llvm-strip
   CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_ARM32=arm-linux-gnueabi-
   CLANG_TRIPLE=aarch64-linux-gnu-)

make "${M[@]}" exynos9830_defconfig z3s.config ksu.config
./scripts/config --file out/.config -e KSU -e KSU_MANUAL_HOOK
make "${M[@]}" olddefconfig
grep -q '^CONFIG_KSU=y' out/.config && grep -q '^CONFIG_KSU_MANUAL_HOOK=y' out/.config
grep -q '^CONFIG_MODEL_Z3S=y' out/.config

[ "${CONFIG_ONLY:-0}" = 1 ] && exit 0
{
  # header UAPI dan SELinux dibuat dulu karena dibutuhkan KernelSU
  make -j"$(nproc)" "${M[@]}" headers_install security/selinux/
  make -j"$(nproc)" "${M[@]}"
} 2>&1 | tee "$WORK/build.log"

# Paket AnyKernel3
cd "$WORK"
rm -rf ak3 && git clone -q --depth 1 https://github.com/osm0sis/AnyKernel3 ak3
rm -rf ak3/.git ak3/.github
cp kernel/out/arch/arm64/boot/Image ak3/Image
DTB="$(find kernel/out/arch/arm64/boot/dts -name 'exynos9830.dtb' | head -n1)"
[ -n "$DTB" ] && cp "$DTB" ak3/dtb
cat > ak3/anykernel.sh <<'AK'
### AnyKernel3 Ramdisk Mod Script
properties() { '
kernel.string=universal9830 KernelSU Next (z3s)
do.devicecheck=1
do.modules=0
do.systemless=1
do.cleanup=1
device.name1=z3s
'; }
BLOCK=/dev/block/by-name/boot;
IS_SLOT_DEVICE=0;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;
. tools/ak3-core.sh;
split_boot;
flash_boot;
AK
(cd ak3 && zip -qr9 "$WORK/z3s-KSUNext.zip" . -x '*.md')
echo "SELESAI: $WORK/z3s-KSUNext.zip"
