create_clock -name CLOCK_50 -period 20.000 [get_ports CLOCK_50]
create_clock -name altera_reserved_tck -period 33.333 [get_ports altera_reserved_tck]
set_clock_groups -asynchronous -group [get_clocks CLOCK_50] -group [get_clocks altera_reserved_tck]
derive_clock_uncertainty
set_false_path -from [get_ports {KEY[*] SW[*] ADC_DOUT GPIO[*]}]
set_false_path -to [get_ports {LEDR[*] HEX0[*] HEX1[*] HEX2[*] HEX3[*] HEX4[*] HEX5[*] ADC_CONVST ADC_SCLK ADC_DIN GPIO[*]}]
set_input_delay -clock altera_reserved_tck -clock_fall 3 [get_ports {altera_reserved_tdi altera_reserved_tms}]
set_output_delay -clock altera_reserved_tck 3 [get_ports altera_reserved_tdo]
