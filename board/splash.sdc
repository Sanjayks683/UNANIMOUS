create_clock -name sys_clk -period 20.000 [get_ports {clk}]
# Pushbuttons and the reset supervisor are asynchronous board inputs.
set_false_path -from [get_ports {buttons_n[*]}]
set_false_path -from [get_ports {reset_n}]
# LEDs and asynchronous serial TX have no external capture clock.
set_false_path -to [get_ports {leds[*]}]
set_false_path -to [get_ports {tx}]
