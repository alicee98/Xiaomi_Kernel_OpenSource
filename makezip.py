from pathlib import Path as P
import struct,hashlib,os,subprocess,sys,zipfile,shutil,re,zlib
target,variant=sys.argv[1:]
base=P(target);k=(base/'arch/arm64/boot/Image').read_bytes()
assert k[56:60]==b'ARMd' and len(k)>10_000_000
assert k.count(b'IKCFG_ST\x1f\x8b')==1
cfg=zlib.decompress(k.split(b'IKCFG_ST\x1f\x8b')[1].join([b'\x1f\x8b',b'']),31)
assert cfg==(base/'.config').read_bytes()
release=(base/'include/config/kernel.release').read_text().strip()
assert b'Linux version '+release.encode() in k
sysmap=(base/'System.map').read_text()
assert ' dsi_display_set_disp_param\n' in sysmap
if target=='testout':
 assert ' ksu_init' in sysmap or ' kernelsu_init' in sysmap or ' ksu_module_init' in sysmap
 assert b'CONFIG_KSU=y\n' in cfg and b'CONFIG_EROFS_FS=y\n' in cfg
crc=next(int(s.split()[0],16) for s in (base/'Module.symvers').read_text().splitlines() if s.split()[1]=='module_layout')
sha=hashlib.sha256(k).hexdigest()
name=f'Munch-4.19.157-{variant}-AnyKernel3-TEST'
build=P('package')/name;build.mkdir(parents=True,exist_ok=True)
for path in ['META-INF','tools']:shutil.copytree(P('ak3')/path,build/path,dirs_exist_ok=True)
shutil.copyfile('ak3/LICENSE',build/'LICENSE')
(build/'Image').write_bytes(k)
ak=(P('ak-template.sh').read_text().replace('@VARIANT@',variant).replace('@EXPECTED@',struct.pack('<Q',crc).hex()).replace('@SHA@',sha))
(build/'anykernel.sh').write_text(ak);(build/'anykernel.sh').chmod(0o755)
(build/'version').write_text('Development build only. No device boot test.\nIncompatible with OS1.0.9.0.ULMIDXM stock vendor.\nNo SUSFS. No vendor, dtbo or vbmeta partition updates.\n')
subprocess.run(['bash','-n',str(build/'anykernel.sh')],check=True)
dst=P('results')/(name+'.zip')
with zipfile.ZipFile(dst,'w',zipfile.ZIP_DEFLATED,compresslevel=6) as z:
 for f in sorted(build.rglob('*')):
  if f.is_file():z.write(f,str(f.relative_to(build)))
with zipfile.ZipFile(dst) as z:
 assert z.testzip()==None and z.read('Image')==k and not any(x in z.namelist() for x in ('dtb','dtbo.img','vendor_boot.img','boot.img','vbmeta.img'))
 for f in ['META-INF/com/google/android/update-binary','tools/busybox','tools/magiskboot','anykernel.sh']:assert (z.getinfo(f).external_attr>>16)&0o111
print(dst, len(k),release,hex(crc),sha,hashlib.sha256(dst.read_bytes()).hexdigest(),flush=True)
