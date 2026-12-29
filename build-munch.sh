#!/usr/bin/env bash
# Rebuild POCO F4 (munch) 4.19.157 comparison Images and experimental AnyKernel3 archives.
# Ubuntu/Debian x86_64: make gcc libc6-dev libssl-dev libelf-dev bc bison flex
# m4 perl git coreutils curl unzip tar xz-utils python3. Use a new work directory for every build.
# Usage: bash build-munch.sh stock /path/to/new-workdir
#        bash build-munch.sh next  /path/to/another-workdir
# Set ANDROID_NDK_ROOT to a local r21e install to avoid the NDK download.
set -euo pipefail
recipe=$(cd "$(dirname "$0")" && pwd)
for item in munch-display.patch erofs-4.19.patch makezip.py ak-template.sh; do
  test -r "$recipe/$item" || { echo "Missing $item" >&2; exit 1; }
done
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
# The Redmi K40S drop omits the display implementation required at link time.
git clone --depth=1 --filter=blob:none --sparse -b dagu-s-oss https://github.com/MiCode/Xiaomi_Kernel_OpenSource.git dagu
test "$(git -C dagu rev-parse HEAD)" = 2f4aa27840d3b7bb61454de676f044fa0dd942c1
git -C dagu sparse-checkout set techpack/display
cp -R dagu/techpack/display src/techpack/
git -C src apply "$recipe/munch-display.patch"
if [[ "$variant" == next ]]; then
  curl --fail --location --retry 3 https://cdn.kernel.org/pub/linux/kernel/v5.x/linux-5.4.290.tar.xz -o linux.tar.xz
  echo '6cc73cf2a7f50580f7d8c7e99d2f2e8ada8b7d2f4e76f5896f0daf691cc2a456  linux.tar.xz' | sha256sum -c -
  tar -xJf linux.tar.xz --strip-components=1 -C src linux-5.4.290/fs/erofs linux-5.4.290/include/trace/events/erofs.h
  git -C src apply "$recipe/erofs-4.19.patch"
  sed -i 's@drivers/staging/erofs/Kconfig@fs/erofs/Kconfig@g' src/drivers/staging/Kconfig
  sed -i '/CONFIG_EROFS_FS.*erofs\//d' src/drivers/staging/Makefile
  printf '\nobj-$(CONFIG_EROFS_FS) += erofs/\n' >>src/fs/Makefile
  export LOCALVERSION=-KSUN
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
git clone --depth 1 https://github.com/osm0sis/AnyKernel3.git ak3
test "$(git -C ak3 rev-parse HEAD)" = 41f04bdb4ee30a44e429c2c1131d5e8bb32b15f1 || {
  git -C ak3 fetch --depth 1 origin 41f04bdb4ee30a44e429c2c1131d5e8bb32b15f1
  git -C ak3 checkout --detach 41f04bdb4ee30a44e429c2c1131d5e8bb32b15f1
}
mkdir -p results
cp "$recipe/ak-template.sh" .
if [[ "$variant" == next ]]; then
  ln -s out testout
  python3 "$recipe/makezip.py" testout KSU-Next
else
  python3 "$recipe/makezip.py" out Base
fi
echo "Experimental only. Not compatible with the stock OS1.0.9.0.ULMIDXM vendor modules."
