// nes_sys.v : NES core + memories + pads. Phase 1: one NROM-128 game
// (16 KB PRG + 8 KB CHR) in BSRAM.
//
// Timing (clk = 21.6 MHz, a dot = 4 clk)
//   Every scanline takes exactly 342 dots (1368 clk): the PPU runs its 341
//   dots (340 on the short line) and then the whole machine waits for the
//   next line. So the HDMI raster (855 x 524 at 27 MHz) stays locked, and the
//   frame rate is 60.27 Hz (real NES: 60.10). The CPU and PPU cannot notice.
//   Inside a dot: slot 1 memory access, slot 2 data latch, slot 3 NES ce.
module nes_sys(
  input             clk,
  input             reset,
  input      [7:0]  pad1,        // 0 A, 1 B, 2 Select, 3 Start, 4 U, 5 D, 6 L, 7 R
  input      [7:0]  pad2,
  output     [15:0] sample,      // unsigned
  output            pix_we,
  output     [8:0]  pix_addr,    // {scanline[0], x}
  output     [5:0]  pix_color,
  output reg        frame_t      // toggles when scanline 0 starts
);
`include "rom_cfg.vh"

  // --- dot / line sequencer -------------------------------------------------
  reg  [10:0] sc;
  wire [8:0]  cycle, scanline;
  wire go = !(cycle == 0 && sc[10:2] != 0);
  wire ce = go && sc[1:0] == 2'd3;
  always @(posedge clk) begin
    if (reset || sc == 11'd1367) sc <= 0;
    else                         sc <= sc + 1'b1;
    if (reset) frame_t <= frame_t;
    else if (sc == 1 && scanline == 0) frame_t <= !frame_t;
  end
  initial begin sc = 0; frame_t = 0; end

  // --- NES ------------------------------------------------------------------
  wire [5:0]  color;
  wire        joy_strobe;
  wire [1:0]  joy_clock;
  wire [21:0] ma;
  wire        rd_cpu, rd_ppu, wr;
  wire [7:0]  md_w;
  reg  [7:0]  q_cpu, q_ppu;
  reg  [7:0]  j1, j2;

  NES nes(
    .clk(clk), .reset(reset), .ce(ce), .mapper_flags(MAPPER_FLAGS),
    .sample(sample), .color(color),
    .joypad_strobe(joy_strobe), .joypad_clock(joy_clock), .joypad_data({j2[0], j1[0]}),
    .audio_channels(5'b11111),
    .memory_addr(ma), .memory_read_cpu(rd_cpu), .memory_din_cpu(q_cpu),
    .memory_read_ppu(rd_ppu), .memory_din_ppu(q_ppu),
    .memory_write(wr), .memory_dout(md_w),
    .cycle(cycle), .scanline(scanline), .dbgadr(), .dbgctr());

  // --- memories -------------------------------------------------------------
  //  0xxxxx PRG   10xxxx CHR   1100xx CIRAM   1110xx CPU RAM
  reg [7:0] prg  [0:16383];
  reg [7:0] chr  [0:8191];
  reg [7:0] ciram[0:2047];
  reg [7:0] wram [0:2047];
  initial begin
    $readmemh(`PRG_HEX, prg);
    $readmemh(`CHR_HEX, chr);
  end
  wire mem_we  = wr && go && sc[1:0] == 2'd1;
  wire sel_prg = !ma[21];
  wire sel_chr = ma[21:20] == 2'b10;
  wire sel_vr  = ma[21:18] == 4'b1100;
  wire sel_wr  = ma[21:18] == 4'b1110;
  reg [7:0] q_prg, q_chr, q_vr, q_wr;
  always @(posedge clk) if (sc[1:0] == 2'd1) q_prg <= prg[ma[13:0]];
  always @(posedge clk) begin
    if (mem_we && sel_chr) chr[ma[12:0]] <= md_w;
    else q_chr <= chr[ma[12:0]];
  end
  always @(posedge clk) begin
    if (mem_we && sel_vr) ciram[ma[10:0]] <= md_w;
    else q_vr <= ciram[ma[10:0]];
  end
  always @(posedge clk) begin
    if (mem_we && sel_wr) wram[ma[10:0]] <= md_w;
    else q_wr <= wram[ma[10:0]];
  end
  wire [7:0] q = sel_prg ? q_prg : sel_chr ? q_chr : sel_vr ? q_vr :
                 sel_wr ? q_wr : 8'h00;
  always @(posedge clk) if (go && sc[1:0] == 2'd2) begin
    if (rd_cpu) q_cpu <= q;
    if (rd_ppu) q_ppu <= q;
  end

  // --- pads -------------------------------------------------------------
  reg [1:0] jc_d;
  always @(posedge clk) if (sc[1:0] == 2'd2) begin
    jc_d <= joy_clock;
    if (joy_strobe) begin
      j1 <= pad1; j2 <= pad2;
    end else begin
      if (jc_d[0] && !joy_clock[0]) j1 <= {1'b1, j1[7:1]};
      if (jc_d[1] && !joy_clock[1]) j2 <= {1'b1, j2[7:1]};
    end
  end

  // --- video --------------------------------------------------------------
  assign pix_we    = ce && !cycle[8] && !scanline[8];
  assign pix_addr  = {scanline[0], cycle[7:0]};
  assign pix_color = color;
endmodule
