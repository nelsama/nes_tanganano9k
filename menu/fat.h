#ifndef FAT_H
#define FAT_H
#ifdef HOST
#include <stdint.h>
typedef uint8_t u8; typedef uint16_t u16; typedef uint32_t u32;
#else
typedef unsigned char u8; typedef unsigned int u16; typedef unsigned long u32;
#endif
#define LIST_N 16
#define NAME_N 28
enum { E_OK, E_SD, E_READ, E_FAT, E_HDR, E_MAP, E_SIZE };
typedef struct { u32 cl; u8 isdir; char name[NAME_N]; } entry_t;
#ifdef HOST
extern u8 buf[512];
extern entry_t list[LIST_N];
#else               // menu RAM: $6000 sector, $6200 pages, $7A00 list
#define buf ((u8 *)0x6000)
#define list ((entry_t *)0x7A00)
#endif
extern u16 list_page;
extern u8 fat_err, list_len, list_more, rom_mapper;
u8 fat_mount(void);
u8 fat_list(u32 dir, u16 page);       // dir 0 = root; list_page = page shown
u8 fat_load(u32 cl);
// partidas: NES_SAVES.DAT en la raíz, contiguo, de SAV_BYTES (tools/crear_saves.py)
#define SAV_SLOTS 256
#define SAV_IDX 2                     // sectores del índice (clave de 4 B por hueco)
#define SAV_SEC 16                    // 8 KB por partida
#define SAV_BYTES ((u32)(SAV_IDX + SAV_SLOTS * SAV_SEC) * 512)
extern u8 sav_ok, rom_bat;
extern u32 sav_lba;
extern u16 rom_ka, rom_kb;            // suma de Fletcher del primer sector del .nes
u8 fat_sav(void);                     // busca NES_SAVES.DAT (sav_ok, sav_lba)
void fat_olvida(void);                // el búfer ya no es el sector que era
// provided by the platform
u8 sd_read(u32 lba);                  // sector -> buf
u8 sd_dma(u32 lba, u8 die, u32 addr); // sector -> PSRAM
void set_flags(u8 lo, u8 hi);
void progress(u16 k, u16 total);
#endif
