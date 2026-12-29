#!/usr/bin/env bash
# Rebuild POCO F4 (munch) 4.19.157 comparison Images. These are not flashable ZIPs.
# Ubuntu/Debian x86_64: make gcc libc6-dev libssl-dev libelf-dev bc bison flex
# m4 perl git coreutils curl unzip. Use a new work directory for every build.
# Usage: bash build-munch.sh stock /path/to/new-workdir
#        bash build-munch.sh next  /path/to/another-workdir
# Set ANDROID_NDK_ROOT to a local r21e install to avoid the NDK download.
set -euo pipefail
variant=${1:?choose stock or next}
case "$variant" in stock|next) ;; *) echo "Expected stock or next" >&2; exit 2;; esac
mkdir -- "${2:?provide an unused work directory}"
cd "$2"
root=$PWD
base=9aba441cf6cd86f1e81ee6a2608e9102b05c52a7
next=8af3d4fec33be32fa5d3f8dae4f380fac45bf2cd
export ARCH=arm64 SUBARCH=arm64 CLANG_TRIPLE=aarch64-linux-gnu-
export CROSS_COMPILE=aarch64-linux-android- CROSS_COMPILE_ARM32=arm-linux-androideabi-
export KBUILD_BUILD_USER=builder KBUILD_BUILD_HOST=munch
if [[ -z "${ANDROID_NDK_ROOT:-}" ]]; then
  curl --fail --location --retry 3 https://dl.google.com/android/repository/android-ndk-r21e-linux-x86_64.zip -o ndk.zip
  echo 'c3ebc83c96a4d7f539bd72c241b2be9dcd29bda9  ndk.zip' | sha1sum -c -
  unzip -q ndk.zip 'android-ndk-r21e/toolchains/llvm/prebuilt/linux-x86_64/*'
  ANDROID_NDK_ROOT=$root/android-ndk-r21e
fi
export PATH="$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/linux-x86_64/bin:$PATH"
clang --version | grep '9.0.9'
aarch64-linux-android-ld -v
git init -q src
git -C src fetch --depth=1 https://github.com/MiCode/Xiaomi_Kernel_OpenSource.git "$base"
git -C src checkout -q --detach FETCH_HEAD
test "$(git -C src rev-parse HEAD)" = "$base"
if [[ "$variant" == next ]]; then
  git clone --branch v3.4.0-legacy --single-branch https://github.com/KernelSU-Next/KernelSU-Next.git ksun
  test "$(git -C ksun rev-parse HEAD)" = "$next"
  ln -s ../../ksun/kernel src/drivers/kernelsu
  printf '\nobj-$(CONFIG_KSU) += kernelsu/\n' >>src/drivers/Makefile
  sed -i '/^endmenu/i source "drivers/kernelsu/Kconfig"' src/drivers/Kconfig
fi
kmake() {
  make -C src -j"${JOBS:-$(nproc)}" O="$root/out" CC=clang HOSTCC=gcc HOSTCFLAGS="-fcommon ${HOSTCFLAGS:-}" "$@"
}
kmake munch_user_defconfig
if [[ "$variant" == next ]]; then
  src/scripts/config --file out/.config -e KSU -d KSU_MANUAL_HOOK -e KSU_SYSCALL_TABLE_HOOK \
    -e EROFS_FS -e EROFS_FS_XATTR -e EROFS_FS_POSIX_ACL -e EROFS_FS_SECURITY \
    -e EROFS_FS_ZIP -e ZRAM_WRITEBACK -d IOSCHED_BFQ
  kmake olddefconfig
  grep -qx CONFIG_KSU=y out/.config
  grep -qx CONFIG_EROFS_FS=y out/.config
  # Run the upstream compatibility checks before building the full kernel.
  kmake security/selinux/
  kmake drivers/kernelsu/
  git -C src diff > next-source.diff
fi
kmake Image
test -s out/arch/arm64/boot/Image
cat out/include/config/kernel.release
sha256sum out/arch/arm64/boot/Image
echo "Compile only. Check vendor module ABI before any device testing."
