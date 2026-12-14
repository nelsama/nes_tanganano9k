"""Host test of fat.c: builds a FAT32 image (MBR or not, LFN, subdirectory,
fragmented files), lists it and checks what the loader writes to the PSRAM."""
import os, random, struct, subprocess, sys
here = os.path.dirname(os.path.abspath(__file__))
B = os.path.join(here, '..', 'build', 'menu'); os.makedirs(B, exist_ok=True)
random.seed(1)

def ines(mapper, prg, chr_, f6=0):
    h = b'NES\x1a' + bytes([prg, chr_, (mapper & 15) << 4 | f6, mapper & 0xF0]) + bytes(8)
    return h + random.randbytes(prg * 16384 + chr_ * 8192)

class Img:
    def __init__(s, part, spc):
        s.part, s.spc = part, spc; s.res, s.fsz = 32, 600
        s.data = part + s.res + 2 * s.fsz
        s.sec = {}; s.fat = {0: 0x0FFFFFF8, 1: 0x0FFFFFFF}
        s.free = list(range(3, 20000));
    def alloc(s, data, frag=False, first=None):
        n = max(1, -(-len(data) // (s.spc * 512)))
        cl = [s.free.pop(random.randrange(3000) if frag else 0) for _ in range(n)]
        if first: s.free.append(cl[0]); cl[0] = first
        for a, b in zip(cl, cl[1:] + [0x0FFFFFFF]): s.fat[a] = b
        for i, c in enumerate(cl):
            for k in range(s.spc):
                o = (i * s.spc + k) * 512
                s.sec[s.data + (c - 2) * s.spc + k] = data[o:o + 512].ljust(512, b'\0')
        return cl[0]
    def contiguo(s, nbytes, start, hueco=False):
        """Clústeres seguidos desde start (sin datos: el archivo vale cero);
        con hueco, la cadena salta un clúster a la mitad."""
        n = -(-nbytes // (s.spc * 512))
        cl = list(range(start, start + n))
        if hueco: cl = cl[:n // 2] + [c + 1 for c in cl[n // 2:]]
        for a, b in zip(cl, cl[1:] + [0x0FFFFFFF]): s.fat[a] = b
        return cl[0]
    def write(s, path):
        b = bytearray(512); b[11:13] = struct.pack('<H', 512); b[13] = s.spc
        b[14:16] = struct.pack('<H', s.res); b[16] = 2
        b[36:40] = struct.pack('<I', s.fsz); b[44:48] = struct.pack('<I', 2); b[510:512] = b'\x55\xaa'
        s.sec[s.part] = bytes(b)
        if s.part:
            m = bytearray(512); m[446 + 4] = 12; m[454:458] = struct.pack('<I', s.part); m[510:512] = b'\x55\xaa'
            s.sec[0] = bytes(m)
        ft = bytearray(s.fsz * 512)
        for c, v in s.fat.items(): ft[c * 4:c * 4 + 4] = struct.pack('<I', v)
        for k in range(s.fsz): s.sec[s.part + s.res + k] = bytes(ft[k * 512:k * 512 + 512])
        with open(path, 'wb') as f:
            for k, v in s.sec.items(): f.seek(k * 512); f.write(v)

cnt = [0]
def dirent(name, cl, size, isdir=False, attr=None, short=None):
    cnt[0] += 1
    short = short or (b'F%06d ' % cnt[0]) + (b'   ' if isdir else b'NES')
    if name == '..': short = b'..         ';
    out = b''
    if name != '..':
        u = name.encode('utf-16le')
        if len(name) % 13: u += b'\0\0'          # (como FAT: sin terminador si llena la entrada)
        while len(u) % 26: u += b'\xff\xff'
        ch = [u[i:i + 26] for i in range(0, len(u), 26)]
        for i in reversed(range(len(ch))):
            c = ch[i]
            out += bytes([(i + 1) | (0x40 if i == len(ch) - 1 else 0)]) + c[:10] + b'\x0f\0\0' + c[10:22] + b'\0\0' + c[22:]
    e = bytearray(32); e[:11] = short; e[11] = attr if attr is not None else (0x10 if isdir else 0x20)
    e[20:22] = struct.pack('<H', cl >> 16); e[26:28] = struct.pack('<H', cl & 0xFFFF); e[28:32] = struct.pack('<I', size)
    return out + bytes(e)

HOST = r'''
#include "fat.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static FILE *f; static u8 mem[2][1<<22]; static unsigned fl;
static int rd(u32 l,u8*d){memset(d,0,512);fseek(f,(long)l*512,0);fread(d,1,512,f);return 1;}
u8 sd_read(u32 l){return rd(l,buf);}
u8 sd_dma(u32 l,u8 die,u32 a){u8 t[512];rd(l,t);for(int i=0;i<512;i++)mem[die][(a+i)&0x3FFFFF]=t[i];return 1;}
void set_flags(u8 lo,u8 hi){fl=lo|hi<<8;}
void progress(u16 k,u16 t){}
void pg_test(void);
static void dump(u32 dir,int lv){for(u16 sk=0;;sk++){if(!fat_list(dir,sk)){printf("ERR %d\n",fat_err);return;}
 static entry_t l[4][LIST_N];int n=list_len,m=list_more;memcpy(l[lv],list,sizeof list);
 for(int i=0;i<n;i++){printf("%d %d %u %s\n",lv,l[lv][i].isdir,l[lv][i].cl,l[lv][i].name);
  if(l[lv][i].isdir&&l[lv][i].name[0]!='.')dump(l[lv][i].cl,lv+1);}
 if(!m){static entry_t a[LIST_N];fat_list(dir,sk);memcpy(a,list,sizeof a);int x=list_len;
  pg_test();fat_list(dir,sk);if(x!=list_len||memcmp(a,list,sizeof(entry_t)*x))printf("SEEK DIFF\n");
  pg_test();fat_list(dir,sk+9);if(list_page!=sk||x!=list_len||memcmp(a,list,sizeof(entry_t)*x))printf("END DIFF %d %d\n",list_page,sk);
  return;}}}
int main(int c,char**v){f=fopen(v[1],"rb");if(!fat_mount()){printf("MOUNT %d\n",fat_err);return 0;}
 if(c==2){dump(0,0);return 0;}
 if(!strcmp(v[2],"sav")){fat_sav();printf("%d %lu\n",sav_ok,(unsigned long)sav_lba);return 0;}
 int r=fat_load(strtoul(v[2],0,10));printf("%d %d %04x\n",r,fat_err,fl);
 f=fopen(v[3],"wb");fwrite(mem,1,sizeof mem,f);fclose(f);}
'''
open(os.path.join(B, 'host.c'), 'w').write(HOST)
exe = os.path.join(B, 'host.exe')
subprocess.check_call(['gcc', '-DHOST', '-O1', '-I', here, '-o', exe, os.path.join(B, 'host.c'), os.path.join(here, 'fat.c')])
run = lambda *a: subprocess.check_output([exe] + list(a), text=True)
ok = True
def check(c, m):
    global ok
    if not c: ok = False; print('FAIL', m)
for part, spc in ((0, 1), (2048, 8), (2048, 64)):
    im = Img(part, spc); files = {}
    for name, rom, frag in (('NROM game.nes', ines(0, 1, 1, 1), True), ('Thirty two k.nes', ines(0, 2, 1), False),
            ('A very long file name that does not fit (U).nes', ines(4, 16, 16), True),
            ('chr ram.nes', ines(2, 8, 0), True), ('big.nes', ines(4, 32, 32), False),
            ('short.nes', ines(1, 2, 1)[:-16], False), ('bad mapper.nes', ines(90, 1, 1), False),
            ('trainer.nes', ines(0, 1, 1, 4), False), ('cnrom malo.nes', ines(0, 2, 4), False)):
        files[name] = (rom, im.alloc(rom, frag))
    d = b''.join(dirent(n, c, len(r)) for n, (r, c) in files.items())
    sub = dirent('..', 0, 0, True) + b''.join(dirent('file %02d.nes' % i, files['big.nes'][1], 9) for i in range(48))
    subc = im.alloc(sub, True)
    SAVB = (2 + 256 * 16) * 512
    savc = im.contiguo(SAVB, 15000, hueco=(spc == 64))
    root = dirent('VOL', 0, 0, attr=8) + dirent('Games', subc, 0, True) + d
    root += dirent('NES_SAVES.DAT', savc, SAVB, short=b'NES_SA~1DAT')
    root += b'\xe5' + dirent('deleted.nes', 5, 0)[1:32] + b'\xe5' + dirent('x.nes', 5, 0)[33:]
    im.alloc(root, True, first=2)
    p = os.path.join(B, 't.img'); im.write(p)
    L = run(p).splitlines()
    names = [x.split(' ', 3)[3] for x in L]
    check(names == ['Games', '..'] + ['file %02d.nes' % i for i in range(48)] + [n[:27] for n in files], 'list %s' % L)
    sv = run(p, 'sav').split()
    if spc == 64:
        check(sv[0] == '0', 'NES_SAVES.DAT fragmentado aceptado')
    else:
        check(sv == ['1', str(im.data + (savc - 2) * spc)], 'NES_SAVES.DAT %s' % sv)
    for n, (r, c) in files.items():
        out = run(p, str(c), os.path.join(B, 'm.bin')).split()
        if n in ('bad mapper.nes', 'trainer.nes'):
            check(out[0] == '0', n); continue
        m = open(os.path.join(B, 'm.bin'), 'rb').read()
        prg, ch = r[4] * 16384, r[5] * 8192; body = r[16:]
        check(out[0] == '1' and m[:prg] == body[:prg], n + ' prg %s' % out)
        want = body[prg:prg + ch]
        got = m[(1 << 22) + 0x200000:][:len(want)]
        check(got == want, n + ' chr')
        sc = lambda x: max(0, (max(x, 1) - 1).bit_length())
        mp = (r[6] >> 4) | (r[7] & 0xF0)
        if n == 'cnrom malo.nes': mp = 3
        exp = mp | sc(r[4]) << 8 | sc(r[5]) << 11 | (r[6] & 1) << 14 | (0 if r[5] else 0x8000)
        check(int(out[2], 16) == exp, n + ' flags %s %04x' % (out[2], exp))
print('OK' if ok else 'FAILED')
