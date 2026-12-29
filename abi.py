#!/usr/bin/env python3
"""Compare versioned imports of ROM modules to kernel and peer exports."""
import csv,sys,struct,collections,pathlib
from elftools.elf.elffile import ELFFile
P=pathlib.Path
def symbols(path):
 with path.open('rb') as f:
  e=ELFFile(f);sec=e.get_section_by_name('__versions')
  imports={}
  if sec:
   for crc,key in struct.iter_unpack('<Q56s',sec.data()):imports[key.split(b'\0')[0].decode()]=crc&0xffffffff
  ids={}
  for sym in e.get_section_by_name('.symtab').iter_symbols():
   if sym.name.startswith('__crc_') and sym['st_shndx']=='SHN_ABS':ids[sym.name[6:]]=sym['st_value']&0xffffffff
  mod=e.get_section_by_name('.modinfo')
  meta=dict(line.split('=',1) for line in mod.data().decode(errors='replace').split('\0') if '=' in line) if mod else {}
  return imports,ids,meta
def main():
 root=P(sys.argv[1]); out=P(sys.argv[2]);label=sys.argv[3]
 peers={};modules={};actual={}
 for f in sorted(root.rglob('*.ko')):
  imp,exp,m=symbols(f)
  peers.update(exp);modules[str(f.relative_to(root))]=(imp,m.get('vermagic',''))
 assert modules
 if (out/'Module.symvers').exists():
  for l in (out/'Module.symvers').read_text().splitlines():
   crc,sym,src,*rest=l.split()
   if src=='vmlinux': actual[sym]=int(crc,16)
 else:
  if (out/'vmlinux').exists():actual=symbols(out/'vmlinux')[1]
  else:
   import subprocess
   data=subprocess.check_output(['aarch64-linux-android-nm','-g','--defined-only',str(out/'kernel/module.o')],text=True)
   for line in data.splitlines():
    if ' A __crc_' in line:actual[line.split()[-1][6:]]=int(line.split()[0],16)
 assert 'module_layout' in actual, list(actual)[:6]
 print('kernel',len(actual),'ROM modules',len(modules),'module_layout kernel',hex(actual['module_layout']),'ROM',collections.Counter(hex(tbl.get('module_layout',0)) for tbl,m in modules.values()))
 summary=collections.Counter();unique=set()
 with open(label+'-abi.tsv','w') as a,open(label+'-diff.tsv','w') as b:
  wr=csv.writer(a,delimiter='\t');det=csv.writer(b,delimiter='\t')
  wr.writerow(['module','imports','match_kernel','match_peer','crc_mismatch','unresolved','vermagic'])
  det.writerow(['module','symbol','rom_crc','kernel_crc','result'])
  for f,(imports,ver) in modules.items():
   counts=collections.Counter()
   for key,v in imports.items():
    if key in actual:status='match_kernel' if actual[key]==v else 'crc_mismatch'
    elif key in peers and peers[key]==v:status='match_peer'
    else:status='unresolved'
    counts[status]+=1
    if status in ('crc_mismatch','unresolved'):
     det.writerow([f,key,hex(v),hex(actual[key]) if key in actual else '',status]);unique.add((status,key))
   summary['modules_with_mismatches']+=int(counts['crc_mismatch']>0)
   summary['modules_with_unresolved']+=int(counts['unresolved']>0)
   summary['modules_without_versions']+=int(not imports)
   wr.writerow([f,len(imports),counts['match_kernel'],counts['match_peer'],counts['crc_mismatch'],counts['unresolved'],ver])
 print(summary,collections.Counter(status for status,k in unique))
if __name__=='__main__':main()
