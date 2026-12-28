// nes_sys.v : NES core + memories + flash-cart ("EverDrive" style) logic.
//
// Timing (clk = 21.6 MHz, a dot = 4 clk)
//   The HDMI raster (858 x 525, 59.94 Hz) is the master: it gives one tick
//   every 1719 pixels (1375.2 clk), 262 per frame, the last one 72 pixels
//   longer. The PPU runs its 341 dots (1364 clk) after each tick and then the
//   whole machine waits for the next one; scanline 0 waits for the frame
//   tick. Real NES: 60.10 Hz. The CPU and PPU cannot notice.
//   Inside a dot: ce ends slot 3; the memory request is registered at the
//   end of slot 1 (2 clk later) and the data is delivered 5 clk after that,
//   1 clk before the ce of the next dot. The PPU uses its data at that ce or
//   later, the CPU one dot later.
//
// Memory
//   CPU RAM and CIRAM: 2 KB BSRAM each.  Menu program: 16 KB BSRAM.
//   PRG ROM / cart RAM: PSRAM die 0 (byte address = mapper address).
//   CHR ROM / RAM     : PSRAM die 1.
//
// Menu mode (after power-on or S2): the CPU sees the menu program at
// $8000-$FFFF, 2 KB CHR RAM (BSRAM, mirrored), and these registers:
//   $4020 W send SPI byte          R last byte received
//   $4021 W bit 0 CS (1 = high), bit 1 fast clock
//         R bit 7 SPI or DMA busy
//   $4022/23/24 W PSRAM byte address, low / mid / high
//   $4025 W 0/1: copy 512 SPI bytes to that PSRAM die (rendering off)
//           2  : copy them to the menu RAM; the address increments
//   $4029 W copy 512 bytes from PSRAM die 0 (at the address) to the menu
//           RAM $6000-$61FF (to save the game's battery RAM); the address
//           increments. Busy in $4021 bit 7.
//   $6000-$7FFF menu RAM (8 KB BSRAM)
//   $4026/27 W mapper flags low / high
//   $4028 W leave the menu: reset and run the game
module nes_sys(
  input             clk,
  input             memclk,
  input             memclk_p,
  input             pll_lock,
  input             reset_in,
  input             to_menu,     // pulse or level: back to the menu
  input      [7:0]  pad1,        // 0 A, 1 B, 2 Select, 3 Start, 4 U, 5 D, 6 L, 7 R
  input      [7:0]  pad2,
  output     [15:0] sample,      // unsigned
  output            pix_we,
  output     [8:0]  pix_addr,    // {scanline[0], x}
  output     [5:0]  pix_color,
  input             line_t,      // HDMI: toggles at every tick
  input             line_f,      // HDMI: the tick is the frame one (scanline 0)
  output reg        locked,      // the NES was waiting at the frame tick
  output reg        menu,
  output            sd_active,
  output            sd_sck, sd_cmd, sd_cs,
  input             sd_dat0,
  output     [1:0]  O_psram_ck,
  output     [1:0]  O_psram_ck_n,
  inout      [1:0]  IO_psram_rwds,
  inout      [15:0] IO_psram_dq,
  output     [1:0]  O_psram_reset_n,
  output     [1:0]  O_psram_cs_n
);
`include "menu_cfg.vh"

  // --- reset / menu ---------------------------------------------------------
  reg [16:0] rcnt;
  reg        launch;
  wire       reset = !rcnt[16];
  initial begin rcnt = 0; menu = 1; launch = 0; end
  always @(posedge clk) begin
    if (to_menu) menu <= 1;
    else if (launch) menu <= 0;
    if (reset_in || to_menu || launch) rcnt <= 0;
    else if (reset) rcnt <= rcnt + 1'b1;
  end

  // --- dot / line sequencer -------------------------------------------------
  localparam [10:0] WAIT = 11'd1372;
  reg  [10:0] sc;
  reg  [3:0]  lt;
  reg  [1:0]  lf;
  wire tick = lt[3] != lt[2];    // one clk later than lf
  wire [8:0]  cycle, scanline;
  wire go = !(cycle == 0 && sc[10:2] != 0);
  wire ce = go && sc[1:0] == 2'd3;
  always @(posedge clk) begin
    lt <= {lt[2:0], line_t};
    lf <= {lf[0], line_f};
    if (reset) sc <= WAIT;
    else if (tick && cycle == 0 && (scanline != 0 || lf[1])) sc <= 0;
    else if (sc != WAIT) sc <= sc + 1'b1;
    if (reset) locked <= 0;
    else if (tick && lf[1]) locked <= (cycle == 0 && scanline == 0);
  end
  initial begin sc = WAIT; lt = 0; lf = 0; locked = 0; end

  // --- NES ------------------------------------------------------------------
  wire [5:0]  color;
  wire        joy_strobe;
  wire [1:0]  joy_clock;
  wire [21:0] pa, ca;
  wire [15:0] cpu_a;
  wire        prd, pwr, crd, cwr, cpu_w;
  wire [7:0]  pdo, cdo;
  reg  [7:0]  q_cpu, q_ppu;
  reg  [7:0]  j1, j2;
  reg  [15:0] flags;
  wire        sel_reg = menu && cpu_a[15:4] == 12'h402;
  wire        sel_ram = menu && cpu_a[15:13] == 3'b011;
  wire        ext_cs  = menu && cpu_a[15] || sel_reg || sel_ram;
  reg  [7:0]  ext_q;

  NES nes(
    .clk(clk), .reset(reset), .ce(ce),
    .mapper_flags({16'h0000, menu ? 16'h8000 : flags}),
    .sample(sample), .color(color),
    .joypad_strobe(joy_strobe), .joypad_clock(joy_clock), .joypad_data({j2[0], j1[0]}),
    .audio_channels(5'b11111),
    .prg_linaddr(pa), .prg_rd(prd), .prg_wr(pwr), .prg_do(pdo), .memory_din_cpu(q_cpu),
    .chr_linaddr(ca), .chr_rd(crd), .chr_wr(cwr), .chr_do(cdo), .memory_din_ppu(q_ppu),
    .cpu_a(cpu_a), .cpu_w(cpu_w), .ext_cs(ext_cs), .ext_dout(ext_q),
    .cycle(cycle), .scanline(scanline), .dbgadr(), .dbgctr());

  // --- request registers (end of slot 1) --------------------------------------
  wire slot1 = go && !reset && sc[1:0] == 2'd1;
  wire p_wram = pa[21:18] == 4'b1110;
  wire c_vram = ca[21:18] == 4'b1100;
  // in the menu, its CHR RAM (the font, 2 KB) is a BSRAM: the PPU does not
  // touch the PSRAM, so the screen stays on while a game is loaded
  wire c_menu = menu && ca[21:20] == 2'b10;
  wire p_ps = !p_wram && !ext_cs, c_ps = !c_vram && !c_menu;

  reg        t0, t1;             // request toggles (die 0, die 1)
  reg        we0, we1;
  reg [21:0] a0, a1;
  reg [7:0]  d0, d1;
  reg        psel, csel;         // last read came from the PSRAM
  reg        cmen;               // last PPU read came from the menu CHR
  reg [4:0]  pdly, cdly;         // delivery delay
  initial begin t0 = 0; t1 = 0; pdly = 0; cdly = 0; end

  // DMA side (below)
  reg        dma_wr;
  reg        rdma;               // PSRAM -> menu RAM ($4029)
  reg [2:0]  rph;
  reg [8:0]  rd_cnt, rd_a;
  reg        rd_we;
  reg [7:0]  rd_d;
  wire       rd_go = rdma && rph == 0;
  reg [1:0]  dma_die;
  reg [21:0] dma_a;
  reg [7:0]  dma_d;

  always @(posedge clk) begin
    pdly <= {pdly[3:0], 1'b0};
    cdly <= {cdly[3:0], 1'b0};
    if (slot1) begin
      if (prd || pwr) begin
        if (p_ps) begin t0 <= !t0; we0 <= pwr; a0 <= pa; d0 <= pdo; end
        psel <= p_ps;
        pdly[0] <= prd;
      end
      if (crd || cwr) begin
        if (c_ps) begin t1 <= !t1; we1 <= cwr; a1 <= ca; d1 <= cdo; end
        csel <= c_ps;
        cmen <= c_menu;
        cdly[0] <= crd;
      end
    end
    // in the menu (rendering off) the CPU and PPU leave the PSRAM alone
    if (rd_go) begin t0 <= !t0; we0 <= 0; a0 <= dma_a; end
    if (dma_wr) begin
      if (dma_die == 0) begin t0 <= !t0; we0 <= 1; a0 <= dma_a; d0 <= dma_d; end
      if (dma_die == 1) begin t1 <= !t1; we1 <= 1; a1 <= dma_a; d1 <= dma_d; end
    end
  end

  // --- BSRAMs ---------------------------------------------------------------
  reg [7:0] wram [0:2047];
  reg [7:0] ciram[0:2047];
  reg [7:0] mrom [0:16383];
  initial $readmemh(`MENU_HEX, mrom);
  reg [7:0] q_wr, q_vr, q_mr;
  always @(posedge clk) begin
    if (slot1 && pwr && p_wram) wram[pa[10:0]] <= pdo;
    else if (slot1 && prd) q_wr <= wram[pa[10:0]];
  end
  always @(posedge clk) begin
    if (slot1 && cwr && c_vram) ciram[ca[10:0]] <= cdo;
    else if (slot1 && crd) q_vr <= ciram[ca[10:0]];
  end
  reg [7:0] mchr[0:2047];
  reg [7:0] q_mc;
  always @(posedge clk) begin
    if (slot1 && cwr && c_menu) mchr[ca[10:0]] <= cdo;
    else if (slot1 && crd) q_mc <= mchr[ca[10:0]];
  end
  always @(posedge clk) if (slot1) q_mr <= mrom[cpu_a[13:0]];
  // menu RAM: single port, the DMA and the CPU never use it together
  reg [7:0] mram[0:8191];
  reg [7:0] q_mm;
  wire        mm_dma = dma_wr && dma_die[1];
  wire [12:0] mm_a   = rd_we ? {4'b0000, rd_a} : mm_dma ? dma_a[12:0] : cpu_a[12:0];
  always @(posedge clk) begin
    if (rd_we) mram[mm_a] <= rd_d;
    else if (mm_dma || slot1 && cpu_w && sel_ram) mram[mm_a] <= mm_dma ? dma_d : pdo;
    else if (slot1) q_mm <= mram[mm_a];
  end

  // --- PSRAM ----------------------------------------------------------------
  wire [15:0] w0, w1;
  nes_psport u_p0(.memclk(memclk), .memclk_p(memclk_p), .resetn(pll_lock), .t(t0), .we(we0),
    .addr(a0), .din(d0), .dout(w0), .ck(O_psram_ck[0]), .cs_n(O_psram_cs_n[0]),
    .rwds(IO_psram_rwds[0]), .dq(IO_psram_dq[7:0]));
  nes_psport u_p1(.memclk(memclk), .memclk_p(memclk_p), .resetn(pll_lock), .t(t1), .we(we1),
    .addr(a1), .din(d1), .dout(w1), .ck(O_psram_ck[1]), .cs_n(O_psram_cs_n[1]),
    .rwds(IO_psram_rwds[1]), .dq(IO_psram_dq[15:8]));
  assign O_psram_ck_n = 2'b00;
  assign O_psram_reset_n = {2{pll_lock}};

  always @(posedge clk) begin
    if (pdly[4]) q_cpu <= !psel ? q_wr : a0[0] ? w0[15:8] : w0[7:0];
    if (cdly[4]) q_ppu <= cmen ? q_mc : !csel ? q_vr : a1[0] ? w1[15:8] : w1[7:0];
  end

  // --- cart registers ---------------------------------------------------------
  wire reg_w = slot1 && cpu_w && sel_reg;
  reg        cs, fast, spi_go, dma;
  reg [7:0]  spi_tx;
  reg [9:0]  dcnt;
  wire       spi_busy, spi_done;
  wire [7:0] spi_rx;
  assign sd_cs = cs;
  assign sd_active = dma;
  initial begin cs = 1; fast = 0; spi_go = 0; dma = 0; dma_wr = 0; flags = 0; rdma = 0; rd_we = 0; end

  always @(posedge clk) begin
    spi_go <= 0; launch <= 0; dma_wr <= 0; rd_we <= 0;
    if (dma_wr) dma_a <= dma_a + 1'b1;
    // PSRAM -> menu RAM: one read every 7 clk (the word is there after 5)
    if (rdma) begin
      rph <= (rph == 6) ? 3'd0 : rph + 1'b1;
      if (rph == 6) begin
        rd_d <= a0[0] ? w0[15:8] : w0[7:0];
        rd_a <= rd_cnt;
        rd_we <= 1;
        dma_a <= dma_a + 1'b1;
        rd_cnt <= rd_cnt + 1'b1;
        if (rd_cnt == 511) rdma <= 0;
      end
    end
    if (reset) begin
      cs <= 1; fast <= 0; dma <= 0; rdma <= 0;
    end else begin
      if (reg_w) case (cpu_a[3:0])
        4'h0: begin spi_tx <= pdo; spi_go <= 1; end
        4'h1: {fast, cs} <= pdo[1:0];
        4'h2: dma_a[7:0] <= pdo;
        4'h3: dma_a[15:8] <= pdo;
        4'h4: dma_a[21:16] <= pdo[5:0];
        4'h5: begin dma_die <= pdo[1:0]; dma <= 1; dcnt <= 0; spi_tx <= 8'hFF; spi_go <= 1; end
        4'h6: flags[7:0] <= pdo;
        4'h7: flags[15:8] <= pdo;
        4'h8: launch <= 1;
        4'h9: begin rdma <= 1; rph <= 0; rd_cnt <= 0; end
        default: ;
      endcase
      if (dma && spi_done) begin
        dma_wr <= 1; dma_d <= spi_rx;
        dcnt <= dcnt + 1'b1;
        if (dcnt == 511) dma <= 0;
        else spi_go <= 1;
      end
    end
    ext_q <= cpu_a[15] ? q_mr : sel_ram ? q_mm : cpu_a[0] ? {spi_busy | spi_go | dma | rdma, 7'd0} : spi_rx;
  end
  nes_spi u_spi(.clk(clk), .go(spi_go), .fast(fast), .tx(spi_tx), .rx(spi_rx),
    .busy(spi_busy), .done(spi_done), .sck(sd_sck), .mosi(sd_cmd), .miso(sd_dat0));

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

// one PSRAM die: a change of t starts an access (clk side registers, stable)
module nes_psport(
  input         memclk, memclk_p, resetn, t, we,
  input  [21:0] addr,
  input  [7:0]  din,
  output [15:0] dout,
  output        ck, cs_n,
  inout         rwds,
  inout  [7:0]  dq
);
  reg ts, td, rd, wr;
  initial begin ts = 0; td = 0; rd = 0; wr = 0; end
  always @(posedge memclk) begin
    ts <= t;
    td <= ts;
    rd <= (ts != td) && !we;
    wr <= (ts != td) && we;
  end
  wire busy;
  psram_chan u_ch(.clk(memclk), .clk_p(memclk_p), .resetn(resetn), .read(rd), .write(wr),
    .addr(addr), .din({din, din}), .byte_write(1'b1), .dout(dout), .busy(busy),
    .psram_ck(ck), .psram_cs_n(cs_n), .psram_rwds(rwds), .psram_dq(dq));
endmodule

// SPI mode 0 byte: slow = clk/64 (337 kHz), fast = clk/4 (5.4 MHz)
module nes_spi(
  input            clk, go, fast,
  input      [7:0] tx,
  output     [7:0] rx,
  output reg       busy, done, sck,
  output           mosi,
  input            miso
);
  reg [7:0] sr;
  reg [5:0] div;
  reg [2:0] n;
  initial begin busy = 0; done = 0; sck = 0; sr = 8'hFF; end
  assign mosi = busy ? sr[7] : 1'b1;
  assign rx = sr;
  reg bitin;
  wire tick = fast ? div[0] : (div[4:0] == 31);
  always @(posedge clk) begin
    done <= 0;
    if (!busy) begin
      sck <= 0; div <= 0; n <= 0;
      if (go) begin busy <= 1; sr <= tx; end
    end else begin
      div <= tick ? 6'd0 : div + 1'b1;
      if (tick) begin
        sck <= !sck;
        if (!sck) bitin <= miso;             // rising edge
        else begin                           // falling edge
          sr <= {sr[6:0], bitin};
          n <= n + 1'b1;
          if (n == 7) begin busy <= 0; done <= 1; end
        end
      end
    end
  end
endmodule
