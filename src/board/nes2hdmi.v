// nes2hdmi.v : NES pixels -> 720x480p raster (858 x 525 at 27 MHz, 59.94 Hz).
// One NES line = 2 HDMI lines; the picture is 256 x 2.5 = 640 pixels wide
// (centre pixel of every pair blended), 240 x 2 lines high. The raster is the
// master: line_t toggles 262 times per frame and the NES starts a scanline;
// line_f = 1 marks the frame tick (scanline 0). The ticks are evenly spaced,
// 1719 pixels (the last one 1791; a scanline needs 1705), so the NES never
// stops for long: a long stop once per frame is heard as a 60 Hz buzz.
// NES line n is shown in HDMI lines 2n .. 2n+1 (2-line buffer): written from
// 560 pixels after the last read of line n-2, 650 before its own first read.
// r, g, b, hs, vs, de come 2 clk after h_tx, v_tx (as hdmi_tx needs).
module nes2hdmi(
  input             clk,        // NES side
  input             we,
  input      [8:0]  waddr,
  input      [5:0]  wdata,
  input             clk_pix,
  output reg        line_t, line_f,
  output reg [9:0]  h_tx, v_tx,
  output reg [7:0]  r, g, b,
  output reg        hs, vs, de
);
  localparam H_TOT = 858, V_TOT = 525, X0 = 40;
  localparam TICK = 1719, F_V = 522, F_H = 600;

  reg [5:0] lb[0:511];
  always @(posedge clk) if (we) lb[waddr] <= wdata;

  reg [9:0] h, v, h_d, v_d;
  reg [2:0] ph;       // phase of the 2.5x scaler, 0..4
  reg [7:0] px;
  reg [10:0] tc;      // pixels since the last tick
  initial begin h = 0; v = 0; ph = 0; px = 0; line_t = 0; line_f = 0; tc = 0; end

  always @(posedge clk_pix) begin
    if (h == H_TOT - 1) begin
      h <= 0;
      v <= (v == V_TOT - 1) ? 10'd0 : v + 1'b1;
    end else h <= h + 1'b1;

    if (h < X0) begin ph <= 0; px <= 0; end
    else begin                              // pixel sequence a a b b b
      ph <= (ph == 4) ? 3'd0 : ph + 1'b1;
      if (ph == 1 || ph == 4) px <= px + 1'b1;
    end

    if (v == F_V && h == F_H) begin
      line_t <= !line_t;  line_f <= 1;  tc <= 0;
    end else if (tc == TICK - 1 && v != F_V) begin
      line_t <= !line_t;  line_f <= 0;  tc <= 0;
    end else if (tc != TICK) tc <= tc + 1'b1;
    // the picture pipeline is 4 stages long
    h_d <= h;  h_tx <= h_d;
    v_d <= v;  v_tx <= v_d;
  end

  // stage 1: address (px valid for pixel h-1)   stage 2: colour number
  // stage 3: rgb   stage 4: output
  reg [5:0]  c2;
  reg        vis1, vis2, vis3, bl1, bl2, bl3, de1, de2, de3, hs1, hs2, hs3, vs1, vs2, vs3;
  reg [8:0]  ra;
  wire [14:0] pal;
  nes_palette u_pal(.c(c2), .rgb(pal));
  reg [14:0] rgb3, prev;
  wire [5:0] ar = rgb3[14:10] + prev[14:10];
  wire [5:0] ag = rgb3[9:5]   + prev[9:5];
  wire [5:0] ab = rgb3[4:0]   + prev[4:0];
  wire [5:0] sr = bl3 ? ar : {rgb3[14:10], rgb3[14]};
  wire [5:0] sg = bl3 ? ag : {rgb3[9:5],   rgb3[9]};
  wire [5:0] sb = bl3 ? ab : {rgb3[4:0],   rgb3[4]};

  always @(posedge clk_pix) begin
    ra   <= {v[1], px};
    vis1 <= h >= X0 && h < X0 + 640 && v < 480;
    bl1  <= ph == 2;
    de1  <= h < 720 && v < 480;
    hs1  <= !(h >= 736 && h < 798);
    vs1  <= !((v > 489 || (v == 489 && h >= 736)) && (v < 495 || (v == 495 && h < 736)));
    c2   <= lb[ra];
    {vis2, bl2, de2, hs2, vs2} <= {vis1, bl1, de1, hs1, vs1};
    rgb3 <= pal;  prev <= rgb3;
    {vis3, bl3, de3, hs3, vs3} <= {vis2, bl2, de2, hs2, vs2};
    {de, hs, vs} <= {de3, hs3, vs3};
    r <= vis3 ? {sr, sr[5:4]} : 8'd0;
    g <= vis3 ? {sg, sg[5:4]} : 8'd0;
    b <= vis3 ? {sb, sb[5:4]} : 8'd0;
  end
endmodule
