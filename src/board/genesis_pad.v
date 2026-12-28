// genesis_pad.v : Sega Genesis / Mega Drive pad (3 or 6 buttons) on a DB9.
// SELECT (TH, DB9 pin 7) is pulsed in a burst every 6 ms; between bursts it
// stays high (the 6-button pad needs > 1.5 ms of rest to restart its count).
//
//   step  TH   up down left right   pin6  pin9
//    0    H    U  D    L    R       B     C
//    1    L    U  D    0    0       A     Start
//    5    L    0  0    0    0       A     Start    <- only a 6-button pad
//    6    H    Z  Y    X    Mode    B     C
//
// A and Start are only taken when left and right both read 0 with TH low: a
// Genesis pad does that, an Atari stick cannot, so it keeps working as before.
// Inputs are active low, outputs active high.
module genesis_pad #(
  parameter STEP = 9,      // step length 2^STEP clocks (23.7 us at 21.6 MHz)
  parameter POLL = 17      // burst period 2^POLL clocks (6 ms)
)(
  input      clk,
  input      pin_up, pin_down, pin_left, pin_right, pin_6, pin_9,
  output reg sel = 1'b1,
  output reg up = 0, down = 0, left = 0, right = 0,
  output reg b = 0, c = 0, a = 0, start = 0,
  output reg x = 0, y = 0, z = 0   // 6-button pad only
);
  // synchroniser; d = {9, 6, right, left, down, up}, 1 = pressed
  reg [5:0] s0 = 0, d = 0;
  always @(posedge clk) begin
    s0 <= ~{pin_9, pin_6, pin_right, pin_left, pin_down, pin_up};
    d  <= s0;
  end

  reg [POLL-1:0] t = 0;
  wire [POLL-STEP-1:0] step = t[POLL-1:STEP];
  wire in_burst = step < 8;
  wire last     = &t[STEP-1:0];           // sample at the end of each step
  reg  six = 0;

  always @(posedge clk) begin
    t   <= t + 1'b1;
    sel <= !(in_burst && step[0]);        // low in steps 1, 3, 5, 7
    if (last && in_burst) case (step[2:0])
      3'd0: {c, b, right, left, down, up} <= d;
      3'd1: begin
        a     <= d[2] && d[3] && d[4];
        start <= d[2] && d[3] && d[5];
      end
      3'd5: six <= &d[3:0];
      3'd6: {x, y, z} <= {3{six}} & {d[2], d[1], d[0]};
      default: ;
    endcase
  end
endmodule
