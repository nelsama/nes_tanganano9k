// sim_sys frames outdir [pad@from-to ...] : runs the nes_sys netlist
// (netlist.h), writes every frame as PPM (last 3 only) and checks the raster.
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>
#include "netlist.h"
#include "pal.h"
int main(int argc, char **argv) {
  int frames = atoi(argv[1]);
  std::string out = argv[2];
  struct P { unsigned pad; int a, b; };
  std::vector<P> ev;
  for (int i = 3; i < argc; i++) { P p; if (sscanf(argv[i], "%x@%d-%d", &p.pad, &p.a, &p.b) == 3) ev.push_back(p); }
  sim_init();
  static uint8_t img[240][256];
  set_reset(1); set_pad1(0); set_pad2(0);
  long t = 0, last = -1, px = 0, badlen = 0;
  for (int i = 0; i < 64; i++) { eval(); tick(); t++; }
  set_reset(0);
  unsigned ft = get_frame_t(); int f = 0, line = -1; unsigned prevx = 999;
  unsigned smin = 65535, smax = 0;
  while (f < frames) {
    unsigned pad = 0;
    for (auto &e : ev) if (f >= e.a && f <= e.b) pad |= e.pad;
    set_pad1(pad);
    eval();
    unsigned s = get_sample(); if (s < smin) smin = s; if (s > smax) smax = s;
    if (get_frame_t() != ft) {
      ft = !ft;
      if (f > 0) {
        if (t - last != 1368L * 262) { badlen++; printf("frame %d: %ld clk\n", f, t - last); }
        if (px != 65536) printf("frame %d: %ld pixels\n", f, px);
      }
      printf("frame %d sample %u..%u\n", f, smin, smax);
      if (f >= frames - 3) {
        char n[300]; snprintf(n, 300, "%s/f%03d.ppm", out.c_str(), f);
        FILE *o = fopen(n, "wb"); fprintf(o, "P6 256 240 255\n");
        for (auto &r : img) for (uint8_t c : r) { unsigned q = pal[c]; uint8_t b[3] = {(uint8_t)((q >> 10) << 3), (uint8_t)((q >> 5 & 31) << 3), (uint8_t)((q & 31) << 3)}; fwrite(b, 1, 3, o); }
        fclose(o);
      }
      f++; last = t; px = 0; line = -1; prevx = 999; smin = 65535; smax = 0;
    }
    if (get_pix_we()) {
      unsigned a = get_pix_addr(), x = a & 255;
      if (x == 0) line++;
      if (line >= 0 && line < 240) img[line][x] = get_pix_color();
      px++; prevx = x;
    }
    tick(); t++;
  }
  printf("bad frame lengths: %ld\n", badlen);
}
