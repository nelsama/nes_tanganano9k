// nes_top.v : NES on the Sipeed Tang Nano 9K (GW1NR-LV9QN88PC6/I5), flash cart.
//   PLL sys : 27 / 5 x 16 = 86.4 MHz, + 90 degrees (PSRAM),
//             CLKOUTD /4 = 21.6 MHz (NES)
//   HDMI    : hdmi_phy (27 x 5 = 135 MHz, CLKDIV /5 = 27 MHz pixel clock)
// Pad 1: joy_* pins, Sega Genesis pad (genesis_pad.v, SELECT on pin 41) or
// Atari stick: C (fire) = A, B (btn2) = B, Start = Start, A = Select, X held 0.4 s =
// back to the menu (like S2). Y + Z or S2 held 2 s = pulse RECONFIG_N: the
// FPGA boots again from its internal flash (MODE1 rests at 0).
// Pins 85 / 86 are still Start / Select (active low). S1 = reset,
// S2 = back to the menu.
// LEDs: 0 NES locked to the HDMI raster, 1 heartbeat, 2 any pad button,
// 3 menu, 4 loading.
module nes_top(
  input        clk27,
  input        btn_s1_n, btn_s2_n, btn_start1, btn_credit,
  output [5:0] led_n,
  output       tmds_ck_p, tmds_ck_n,
  output [2:0] tmds_d_p, tmds_d_n,
  input        joy_up, joy_down, joy_left, joy_right, joy_fire, joy_btn2,
  output       joy_sel,
  output       reconfig_n,
  output       audio_l, audio_r,
  output       sd_sck, sd_cmd, sd_cs,
  input        sd_dat0,
  output [1:0]  O_psram_ck,
  output [1:0]  O_psram_ck_n,
  inout  [1:0]  IO_psram_rwds,
  inout  [15:0] IO_psram_dq,
  output [1:0]  O_psram_reset_n,
  output [1:0]  O_psram_cs_n
);
  wire clk, memclk, memclk_p, clk_pix, lock_s;

  rPLL u_pll_sys(.CLKIN(clk27), .CLKOUT(memclk), .CLKOUTD(clk), .LOCK(lock_s),
    .CLKOUTP(memclk_p), .CLKOUTD3(), .RESET(1'b0), .RESET_P(1'b0), .CLKFB(1'b0),
    .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0), .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b1111));
  defparam u_pll_sys.FCLKIN = "27";
  defparam u_pll_sys.DEVICE = "GW1NR-9C";
  defparam u_pll_sys.IDIV_SEL = 4;
  defparam u_pll_sys.FBDIV_SEL = 15;
  defparam u_pll_sys.ODIV_SEL = 8;
  defparam u_pll_sys.DYN_SDIV_SEL = 4;
  defparam u_pll_sys.PSDA_SEL = "0100";

  // reset: power-on, S1, ~12 ms
  reg [1:0]  rs = 0;
  reg [18:0] por = 0;
  wire reset = !por[18];
  always @(posedge clk) begin
    rs <= {rs[0], btn_s1_n};
    if (!lock_s || !rs[1]) por <= 0;
    else if (reset) por <= por + 1'b1;
  end
  // pad; opposite directions together are ignored
  wire g_up, g_down, g_left, g_right, g_b, g_c, g_a, g_start, g_x, g_y, g_z;
  genesis_pad u_pad(.clk(clk), .pin_up(joy_up), .pin_down(joy_down), .pin_left(joy_left),
    .pin_right(joy_right), .pin_6(joy_btn2), .pin_9(joy_fire), .sel(joy_sel),
    .up(g_up), .down(g_down), .left(g_left), .right(g_right), .b(g_b), .c(g_c),
    .a(g_a), .start(g_start), .x(g_x), .y(g_y), .z(g_z));
  reg [1:0] bs = 0, bc = 0;             // board buttons, pins 85 / 86
  reg [7:0] p1 = 0;
  always @(posedge clk) begin
    bs <= {bs[0], ~btn_start1};
    bc <= {bc[0], ~btn_credit};
    p1 <= {g_right, g_left, g_down, g_up, g_start | bs[1], g_a | bc[1], g_b, g_c};
  end
  wire [7:0] pad = {p1[7] & ~p1[6], p1[6] & ~p1[7], p1[5] & ~p1[4], p1[4] & ~p1[5], p1[3:0]};

  wire [15:0] sample;
  wire        pix_we, line_t, line_f, locked;
  wire [8:0]  pix_addr;
  wire [5:0]  pix_color;
  // S2, debounced (~3 ms)
  reg [1:0]  m2 = 2'b11;
  reg [15:0] md = 0;
  reg        to_menu = 0;
  reg [23:0] mm = 0;                    // X held: 2^23 clocks = 0.39 s
  always @(posedge clk) begin
    m2 <= {m2[0], btn_s2_n};
    if (m2[1]) md <= 0; else if (!(&md)) md <= md + 1'b1;
    if (!g_x) mm <= 0; else if (!mm[23]) mm <= mm + 1'b1;
    to_menu <= &md || mm[23];
  end
  // leave the core: Y + Z or S2 held for 2 s (43.2e6 clocks); open drain
  reg [25:0] hy = 0, hs2 = 0;
  reg        leave = 0;
  wire       ly = hy == 26'd43_200_000, ls = hs2 == 26'd43_200_000;
  always @(posedge clk) begin
    if (!(g_y && g_z)) hy <= 0; else if (!ly) hy <= hy + 1'b1;
    if (m2[1]) hs2 <= 0; else if (!ls) hs2 <= hs2 + 1'b1;
    if (ly || ls) leave <= 1;
  end
  assign reconfig_n = leave ? 1'b0 : 1'bz;
  wire menu, sd_active;
  nes_sys u_sys(.clk(clk), .memclk(memclk), .memclk_p(memclk_p), .pll_lock(lock_s),
    .reset_in(reset), .to_menu(to_menu), .menu(menu), .sd_active(sd_active),
    .sd_sck(sd_sck), .sd_cmd(sd_cmd), .sd_cs(sd_cs), .sd_dat0(sd_dat0),
    .O_psram_ck(O_psram_ck), .O_psram_ck_n(O_psram_ck_n), .IO_psram_rwds(IO_psram_rwds),
    .IO_psram_dq(IO_psram_dq), .O_psram_reset_n(O_psram_reset_n), .O_psram_cs_n(O_psram_cs_n),
    .pad1(pad), .pad2(8'h00), .sample(sample),
    .pix_we(pix_we), .pix_addr(pix_addr), .pix_color(pix_color),
    .line_t(line_t), .line_f(line_f), .locked(locked));

  wire [7:0] r, g, b;
  wire hs, vs, de;
  wire [9:0] h_tx, v_tx;
  nes2hdmi u_v2h(.clk(clk), .we(pix_we), .waddr(pix_addr), .wdata(pix_color),
    .clk_pix(clk_pix), .line_t(line_t), .line_f(line_f), .h_tx(h_tx), .v_tx(v_tx), .r(r), .g(g), .b(b), .hs(hs), .vs(vs), .de(de));

  // HDMI with 48 kHz audio (DVI only: FULL => false in hdmi_tx.vhd)
  wire        audio_req;
  wire [15:0] haudio;
  wire [9:0]  q0, q1, q2;
  hdmi_audio u_haud(.clk(clk), .sample(sample), .audio_req(audio_req), .audio(haudio));
  hdmi_tx u_tx(.clk(clk_pix), .h_cnt(h_tx), .v_cnt(v_tx), .hs(hs), .vs(vs), .de(de),
    .rgb({r, g, b}), .audio_req(audio_req), .audio(haudio), .q0(q0), .q1(q1), .q2(q2));
  hdmi_phy u_phy(.clk_27(clk27), .clk_pixel(clk_pix), .q0(q0), .q1(q1), .q2(q2),
    .tmds_c0_p(tmds_d_p[0]), .tmds_c0_n(tmds_d_n[0]),
    .tmds_c1_p(tmds_d_p[1]), .tmds_c1_n(tmds_d_n[1]),
    .tmds_c2_p(tmds_d_p[2]), .tmds_c2_n(tmds_d_n[2]),
    .tmds_ck_p(tmds_ck_p), .tmds_ck_n(tmds_ck_n));

  // first-order sigma-delta DAC
  reg [15:0] smp = 0;
  reg [16:0] acc = 0;
  always @(posedge clk) begin
    smp <= sample;
    acc <= {1'b0, acc[15:0]} + {1'b0, smp};
  end
  assign audio_l = acc[16];
  assign audio_r = acc[16];

  reg [23:0] beat = 0;
  always @(posedge clk) beat <= beat + 1'b1;
  assign led_n = ~{1'b0, sd_active, menu, |pad, beat[23], locked};
endmodule
