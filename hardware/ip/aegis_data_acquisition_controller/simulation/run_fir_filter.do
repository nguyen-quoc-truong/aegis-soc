# Tao thu vien lam viec va bien dich cac file
vlib work
vlog ../rtl/fir_filter.v
vlog tb_fir_filter.v
vsim work.tb_fir_filter

# Nhom ngo vao va ngo ra, ve dang song de so sanh truoc va sau khi loc
add wave -divider "Input"
add wave -label sample -radix unsigned -format Analog-Step -min 0 -max 4095 -height 120 /tb_fir_filter/sample
add wave -divider "Output"
add wave -label filtered -radix unsigned -format Analog-Step -min 0 -max 4095 -height 120 /tb_fir_filter/filtered
add wave -label filtered_valid /tb_fir_filter/filtered_valid

# Nhom tinh toan ben trong
add wave -divider "Internal"
add wave -label index -radix unsigned /tb_fir_filter/device_under_test/index
add wave -label coefficient -radix decimal /tb_fir_filter/device_under_test/coefficient
add wave -label accumulator -radix decimal /tb_fir_filter/device_under_test/accumulator

# Chay mo phong va thu phong vua toan bo song
run -all
wave zoom full