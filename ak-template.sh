### AnyKernel3 by osm0sis. Experimental Xiaomi Munch comparison build.
properties() { '
kernel.string=POCO F4 - Linux 4.19.157 - @VARIANT@ - TEST
do.devicecheck=1
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=1
device.name1=munch
device.name2=munch_global
device.name3=munch_in
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
'; }

BLOCK=boot
IS_SLOT_DEVICE=1
RAMDISK_COMPRESSION=auto
PATCH_VBMETA_FLAG=0
. tools/ak3-core.sh

# Check before accessing the boot partition. No writes to vendor.
expected="@EXPECTED@"
ui_print "Munch / @VARIANT@ - experimental, untested on hardware"
ui_print "Checking vendor ABI..."
checked=0
for module in /vendor/lib/modules/*.ko; do
  [ -f "$module" ] || continue
  # ARM64 __versions records have an 8-byte CRC followed by the symbol name.
  # Inspect the aligned module_layout entry in a stream, using bundled tools.
  actual=$(hexdump -v -e '8/1 "%02x" "\n"' "$module" | awk '
    prev == "6d6f64756c655f6c" && $0 == "61796f7574000000" && length(crc) == 16 && substr(crc,9) == "00000000" && crc != "0000000000000000" { print crc; exit }
    { crc=prev; prev=$0 }')
  [ "$actual" = "$expected" ] || abort "Incompatible or unknown module ABI: ${module##*/}" "Boot partition unchanged."
  checked=$((checked+1))
done
[ "$checked" -gt 0 ] || abort "No vendor modules available to verify. Boot partition unchanged."
ui_print "Checked module_layout on $checked vendor modules."
[ -s "$AKHOME/Image" ] || abort "No kernel image."
[ "$(sha256sum "$AKHOME/Image" | cut -d ' ' -f1)" = "@SHA@" ] || abort "Kernel checksum mismatch."
split_boot
flash_boot
