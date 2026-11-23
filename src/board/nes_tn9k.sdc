create_clock -name clk27    -period 37.037 -waveform {0 18.518} [get_ports {clk27}]
create_clock -name memclk   -period 11.574 -waveform {0 5.787}     [get_nets {memclk}]
create_clock -name memclk_p -period 11.574 -waveform {2.894 8.681} [get_nets {memclk_p}]
create_clock -name clk      -period 46.296 -waveform {0 23.148} [get_nets {clk}]
create_clock -name clk135   -period 7.407  -waveform {0 3.704}  [get_nets {clk135}]
create_clock -name clk_pix  -period 37.037 -waveform {0 18.518} [get_nets {clk_pix}]
set_clock_groups -asynchronous -group [get_clocks {clk27}] -group [get_clocks {clk memclk memclk_p}] -group [get_clocks {clk135 clk_pix}]
set_false_path -from [get_ports {btn_s1_n btn_s2_n btn_start1 btn_credit joy_up joy_down joy_left joy_right joy_fire joy_btn2 sd_dat0}]
// The NES core registers only change on ce (every 4th clk); their first use
// is the request in slot 1, 2 clk later. Everything else on clk is short
// logic that fits one period with a large margin (check it in the report).
set_multicycle_path -from [get_clocks {clk}] -to [get_clocks {clk}] -setup -end 2
set_multicycle_path -from [get_clocks {clk}] -to [get_clocks {clk}] -hold -end 1
// request address / data -> memclk: stable one more memclk before its use;
// PSRAM word -> q_cpu / q_ppu: 4 memclk of margin.
set_multicycle_path -from [get_clocks {clk}] -to [get_clocks {memclk}] -setup -end 2
set_multicycle_path -from [get_clocks {clk}] -to [get_clocks {memclk}] -hold -end 1
set_multicycle_path -from [get_clocks {memclk}] -to [get_clocks {clk}] -setup -start 2
set_multicycle_path -from [get_clocks {memclk}] -to [get_clocks {clk}] -hold -start 1
