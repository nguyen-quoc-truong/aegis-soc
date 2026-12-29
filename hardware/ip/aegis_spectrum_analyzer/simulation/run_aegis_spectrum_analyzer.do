# Tao thu vien lam viec va bien dich cac file
vlib work
vlog ../rtl/twiddle_table.v
vlog ../rtl/fast_fourier_transform.v
vlog ../rtl/aegis_spectrum_analyzer.v
vlog tb_aegis_spectrum_analyzer.v
vsim work.tb_aegis_spectrum_analyzer

# Nhom mau dua vao
add wave -divider "Input"
add wave -label sample -radix unsigned -format Analog-Step -min 0 -max 4095 -height 80 /tb_aegis_spectrum_analyzer/sample

# Nhom tinh toan ben trong
add wave -divider "Internal"
add wave -label state -radix unsigned /tb_aegis_spectrum_analyzer/device_under_test/transform/state
add wave -label stage -radix unsigned /tb_aegis_spectrum_analyzer/device_under_test/transform/stage
add wave -label butterfly -radix unsigned /tb_aegis_spectrum_analyzer/device_under_test/transform/butterfly

# Nhom ket qua
add wave -divider "Output"
add wave -label busy /tb_aegis_spectrum_analyzer/device_under_test/busy
add wave -label amplitude -radix decimal -format Analog-Step -min 0 -max 33000 -height 80 /tb_aegis_spectrum_analyzer/spectrum_value

# Chay mo phong va thu phong vua toan bo song
run -all
wave zoom full
