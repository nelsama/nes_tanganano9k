// menu.c : file browser of the flash cart (runs on the NES CPU)
#include "fat.h"
#define REG(a) (*(volatile u8 *)(a))
#define PPUCTRL REG(0x2000)
#define PPUMASK REG(0x2001)
#define PPUSTAT REG(0x2002)
#define PPUSCRL REG(0x2005)
#define PPUADDR REG(0x2006)
#define PPUDATA REG(0x2007)
#define SPI REG(0x4020)
#define SPI_ST REG(0x4021)

extern const u8 font[];
static u8 sdhc;

// --- SD card ------------------------------------------------------------------
static u8 __fastcall__ xfer(u8 b) {
  SPI = b;
  while (SPI_ST & 0x80) ;
  return SPI;
}
static u8 speed;          // 0 slow, 2 fast
static void deselect(void) { SPI_ST = speed | 1; xfer(0xFF); }
static u8 command(u8 c, u32 arg, u8 crc) {
  u8 i, r;
  deselect();
  SPI_ST = speed;
  xfer(0xFF);
  xfer(c | 0x40);
  xfer((u8)(arg >> 24)); xfer((u8)(arg >> 16)); xfer((u8)(arg >> 8)); xfer((u8)arg);
  xfer(crc);
  for (i = 0; i < 10; ++i) {
    r = xfer(0xFF);
    if (!(r & 0x80)) break;
  }
  return r;
}
static u8 sd_init(void) {
  u8 i, r, v2;
  u16 n;
  speed = 0;
  SPI_ST = 1;
  for (i = 0; i < 12; ++i) xfer(0xFF);
  for (n = 0; n < 50; ++n) if (command(0, 0, 0x95) == 1) break;
  if (n == 50) return 0;
  v2 = 0;
  if (command(8, 0x1AA, 0x87) == 1) {
    xfer(0xFF); xfer(0xFF); xfer(0xFF);
    if (xfer(0xFF) != 0xAA) return 0;
    v2 = 1;
  }
  for (n = 0; n < 2000; ++n) {
    command(55, 0, 0xFF);
    r = command(41, v2 ? 0x40000000UL : 0, 0xFF);
    if (r == 0) break;
  }
  if (r) return 0;
  sdhc = 0;
  if (v2) {
    if (command(58, 0, 0xFF)) return 0;
    if (xfer(0xFF) & 0x40) sdhc = 1;
    xfer(0xFF); xfer(0xFF); xfer(0xFF);
  }
  if (!sdhc && command(16, 512, 0xFF)) return 0;
  speed = 2;
  deselect();
  return 1;
}
static u8 start_read(u32 lba) {
  u16 n;
  u8 r;
  if (!sdhc) lba <<= 9;
  if (command(17, lba, 0xFF)) return 0;
  for (n = 0; n < 20000; ++n) {
    r = xfer(0xFF);
    if (r == 0xFE) return 1;
    if (r != 0xFF) return 0;
  }
  return 0;
}
u8 sd_dma(u32 lba, u8 die, u32 addr) {
  if (!start_read(lba)) { deselect(); return 0; }
  REG(0x4022) = (u8)addr;
  REG(0x4023) = (u8)(addr >> 8);
  REG(0x4024) = (u8)(addr >> 16);
  REG(0x4025) = die;
  while (SPI_ST & 0x80) ;
  xfer(0xFF); xfer(0xFF);
  deselect();
  return 1;
}
u8 sd_read(u32 lba) { return sd_dma(lba, 2, 0); }   // menu RAM $6000
// buf ($6000) -> sector lba
static u8 sd_write(u32 lba) {
  u16 i;
  if (!sdhc) lba <<= 9;
  if (command(24, lba, 0xFF)) { deselect(); return 0; }
  xfer(0xFF);
  xfer(0xFE);
  for (i = 0; i < 512; ++i) xfer(buf[i]);
  xfer(0xFF); xfer(0xFF);
  if ((xfer(0xFF) & 0x1F) != 0x05) { deselect(); return 0; }
  for (i = 0; i < 60000U; ++i) if (xfer(0xFF)) break;   // ocupada mientras da 0
  deselect();
  return i < 60000U;
}
// 512 bytes de la PSRAM (die 0) -> buf
static void ps_buf(u32 addr) {
  REG(0x4022) = (u8)addr;
  REG(0x4023) = (u8)(addr >> 8);
  REG(0x4024) = (u8)(addr >> 16);
  REG(0x4029) = 1;
  while (SPI_ST & 0x80) ;
  fat_olvida();
}
void set_flags(u8 lo, u8 hi) { REG(0x4026) = lo; REG(0x4027) = hi; }

// --- screen -------------------------------------------------------------------
static void vblank(void) {
  (void)PPUSTAT;
  while (!(PPUSTAT & 0x80)) ;
}
static void vaddr(u16 a) { PPUADDR = (u8)(a >> 8); PPUADDR = (u8)a; }
static void off(void) { vblank(); PPUMASK = 0; }
static void on(void) { vblank(); PPUSCRL = 0; PPUSCRL = 0; PPUCTRL = 0; PPUMASK = 0x0A; }
static void at(u8 x, u8 y, const char *s) {
  vaddr(0x2000 + ((u16)y << 5) + x);
  while (*s) PPUDATA = *s++;
}
static void cls(void) {
  u16 i;
  vaddr(0x2000);
  for (i = 0; i < 1024; ++i) PPUDATA = 0;
}
static void hexb(u8 v) {
  static const char h[] = "0123456789ABCDEF";
  PPUDATA = h[v >> 4];
  PPUDATA = h[v & 15];
}
// Barra de carga: 24 casillas en la fila BAR_Y (tile 1 vacía, 127 llena). La
// pantalla sigue encendida (el menú lee su fuente de una BSRAM, no de la
// PSRAM): las casillas se pintan en el VBLANK.
#define BAR_Y 15
#define BAR_N 24
static u8 bar_hecho;
static u16 bar_paso;
void progress(u16 k, u16 total) {
  u8 n;
  if (k == 0) {
    bar_hecho = 0;
    bar_paso = total / BAR_N;
    if (!bar_paso) bar_paso = 1;
  }
  n = (k >= total) ? BAR_N : (u8)(k / bar_paso);
  if (n > BAR_N) n = BAR_N;
  if (n <= bar_hecho) return;
  vblank();
  vaddr(0x2000 + (BAR_Y << 5) + 4 + bar_hecho);
  for (; bar_hecho < n; ++bar_hecho) PPUDATA = 127;
  PPUSCRL = 0;
  PPUSCRL = 0;
  PPUCTRL = 0;
}
static const char *const msgs[] = {"", "NO SD CARD", "SD READ ERROR", "NOT FAT32",
  "BAD NES FILE", "MAPPER NOT SUPPORTED", "BAD SIZE"};

static u8 pad_now, pad_new;
static void readpad(void) {
  u8 i, p, old = pad_now;
  p = 0;
  REG(0x4016) = 1;
  REG(0x4016) = 0;
  for (i = 0; i < 8; ++i) p = (p << 1) | (REG(0x4016) & 1);
  pad_now = p;              // A B Sel Start U D L R
  pad_new = p & ~old;
}

static u32 dir_stack[6];
static u16 page_stack[6];
static u8 depth, sel;
static u32 dir;
static u16 page;

// Subirla en cada release (releases/README.md y la etiqueta de git).
#define VERSION "1.0.0"

static void title(void) {
  at(3, 2, "TANG NANO 9K  NES CART");
  at(3, 3, "VERSION " VERSION);
}

static void fail(void) {
  off();
  cls();
  title();
  at(4, 12, msgs[fat_err]);
  if (fat_err == E_MAP) { PPUDATA = ' '; hexb(rom_mapper); }
  at(4, 16, "PRESS A");
  vaddr(0x3F00);
  PPUDATA = 0x0F;
  on();
  do { vblank(); readpad(); } while (!(pad_new & 0x80));
}

static void title(void);
// Pantalla de carga: el nombre del juego y la barra vacía.
static void cargando(const char *nombre) {
  u8 i;
  off();
  cls();
  title();
  at(4, 11, "LOADING");
  at(3, 13, nombre);
  vaddr(0x2000 + (BAR_Y << 5) + 3);
  PPUDATA = '[';
  for (i = 0; i < BAR_N; ++i) PPUDATA = 1;
  PPUDATA = ']';
  on();
}

static void draw(void) {
  u8 i;
  off();
  cls();
  title();
  if (!list_len) at(4, 10, "NO NES FILES HERE");
  for (i = 0; i < list_len; ++i) {
    vaddr(0x2000 + ((u16)(i + 5) << 5) + 2);
    PPUDATA = list[i].isdir ? '/' : ' ';
    at(3, i + 5, list[i].name);
  }
  if (page) at(3, 23, "< LEFT");
  if (list_more) at(21, 23, "RIGHT >");
  at(3, 25, "A OPEN  B BACK  SEL+<> x8");
  if (!sav_ok) at(3, 27, "NO NES_SAVES.DAT: NO SAVING");
  vaddr(0x3F00);
  PPUDATA = 0x0F;
  if (list_len) at(1, sel + 5, ">");
  on();
}

static void move(u8 n) {
  vblank();
  at(1, sel + 5, " ");
  sel = n;
  at(1, sel + 5, ">");
  PPUSCRL = 0;
  PPUSCRL = 0;
  PPUCTRL = 0;
}

static u8 rep;

// --- partidas (NES_SAVES.DAT) -------------------------------------------------------
// Al lanzar un juego con batería se busca su hueco en NES_SAVES.DAT (por una clave:
// el primer sector del .nes y su nombre) y sus 8 KB pasan a la RAM del cartucho
// en la PSRAM. Queda anotado en la RAM del menú, que sobrevive al juego: al
// volver al menú con S2, esos 8 KB se escriben en su hueco.
#define REC ((u8 *)0x7F00)            // 'S', 'V', hueco, base (alto) en la PSRAM
static u32 sav_base(u8 hi) { return (u32)hi << 16; }
static u32 sav_dat(u8 hueco, u8 k) {
  return sav_lba + SAV_IDX + (u32)hueco * SAV_SEC + k;
}
// hueco de la clave (o uno libre, que se anota): 1 + hueco, 0 si no hay sitio
static u16 sav_hueco(u32 clave) {
  u8 s, e, libre_s = 0xFF, libre_e = 0;
  u32 *t = (u32 *)buf;
  for (s = 0; s < SAV_IDX; ++s) {
    if (!sd_read(sav_lba + s)) return 0;
    fat_olvida();
    for (e = 0; e < 128; ++e) {
      if (t[e] == clave) return 1 + s * 128 + e;
      if (!t[e] && libre_s == 0xFF) { libre_s = s; libre_e = e; }
    }
  }
  if (libre_s == 0xFF) return 0;
  if (!sd_read(sav_lba + libre_s)) return 0;
  fat_olvida();
  t[libre_e] = clave;
  if (!sd_write(sav_lba + libre_s)) return 0;
  return 1 + libre_s * 128 + libre_e;
}
static void partida_carga(const char *nombre) {
  u16 a = rom_ka, b = rom_kb, h;
  u8 i, hi;
  for (i = 0; i < NAME_N && nombre[i]; ++i) { a += (u8)nombre[i]; b += a; }
  h = sav_hueco((((u32)b << 16) | a) | 1);
  if (!h) return;
  --h;
  hi = rom_mapper == 5 ? 0x10 : 0x3C;           // MMC5: su RAM en $100000
  for (i = 0; i < SAV_SEC; ++i)
    if (!sd_dma(sav_dat((u8)h, i), 0, sav_base(hi) + ((u32)i << 9))) return;
  REC[2] = (u8)h;
  REC[3] = hi;
  REC[0] = 'S';
  REC[1] = 'V';
}
static void partida_guarda(void) {
  u8 i;
  if (REC[0] != 'S' || REC[1] != 'V' || !sav_ok) return;
  off();
  cls();
  title();
  at(4, 12, "SAVING...");
  on();
  for (i = 0; i < SAV_SEC; ++i) {
    ps_buf(sav_base(REC[3]) + ((u32)i << 9));
    if (!sd_write(sav_dat(REC[2], i))) { fat_err = E_READ; return; }
  }
  REC[0] = 0;
}

static void browse(void) {
  u8 redraw, step;
  entry_t *e;
  depth = 0; dir = 0; page = 0; sel = 0;
  for (;;) {
    if (!fat_list(dir, page)) return;
    page = list_page;
    if (sel >= list_len) sel = list_len ? list_len - 1 : 0;
    draw();
    redraw = 0;
    while (!redraw) {
      vblank();
      readpad();
      if (pad_now & 0x0F) {                    // auto repeat
        if (++rep >= 12) { rep = 10; pad_new |= pad_now & 0x0F; }
      } else rep = 0;
      step = (pad_now & 0x20) ? 8 : 1;         // Select held: 8 pages
      if ((pad_new & 0x04) && list_len) {
        if (sel + 1 < list_len) move(sel + 1);
        else if (list_more) { ++page; sel = 0; redraw = 1; }
        else if (page) { page = 0; sel = 0; redraw = 1; }
        else move(0);
      } else if ((pad_new & 0x08) && list_len) {
        if (sel) move(sel - 1);
        else if (page) { --page; sel = LIST_N - 1; redraw = 1; }
        else move(list_len - 1);
      } else if ((pad_new & 0x01) && list_more) { page += step; sel = 0; redraw = 1; }
      else if ((pad_new & 0x02) && page) {
        page = page > step ? page - step : 0; sel = 0; redraw = 1;
      } else if ((pad_new & 0x40) && depth) {
        --depth; dir = dir_stack[depth]; page = page_stack[depth]; sel = 0; redraw = 1;
      } else if ((pad_new & 0x90) && list_len) {
        e = &list[sel];
        redraw = 1;
        if (e->isdir) {
          if (e->name[0] == '.' && e->name[1] == '.') {
            if (depth) { --depth; dir = dir_stack[depth]; page = page_stack[depth]; }
          } else if (depth < 6) {
            dir_stack[depth] = dir; page_stack[depth] = page; ++depth;
            dir = e->cl; page = 0;
          }
          sel = 0;
        } else {
          cargando(e->name);
          if (fat_load(e->cl)) {
            if (rom_bat && sav_ok) partida_carga(e->name);
            PPUCTRL = 0;
            PPUMASK = 0;
            REG(0x4028) = 1;                    // run the game
            for (;;) ;
          }
          fail();
          fat_err = 0;
        }
      }
    }
  }
}

void main(void) {
  u16 i;
  u8 j;
  PPUCTRL = 0;
  PPUMASK = 0;
  vblank();
  vblank();
  // palette
  vaddr(0x3F00);
  for (j = 0; j < 8; ++j) { PPUDATA = 0x0F; PPUDATA = 0x21; PPUDATA = 0x21; PPUDATA = 0x30; }
  // font: 1 bit per pixel, tiles 0..127, both planes
  vaddr(0);
  for (i = 0; i < 1024; i += 8) {
    for (j = 0; j < 8; ++j) PPUDATA = font[i + j];
    for (j = 0; j < 8; ++j) PPUDATA = font[i + j];
  }
  cls();
  for (;;) {
    fat_err = E_SD;
    if (sd_init() && fat_mount()) {
      fat_sav();
      partida_guarda();
      if (!fat_err) browse();
    }
    fail();
  }
}
