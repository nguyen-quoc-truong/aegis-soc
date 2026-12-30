# Tao thu vien lam viec va bien dich cac file
vlib work
vlog ../rtl/clap_detector.v
vlog tb_clap_detector.v
vsim work.tb_clap_detector

# Nhom ngo vao
add wave -divider "Input"
add wave -label sample -radix unsigned -format Analog-Step -min 0 -max 3300 -height 80 /tb_clap_detector/sample

# Nhom tinh toan ben trong
add wave -divider "Internal"
add wave -label background -radix unsigned -format Analog-Step -min 0 -max 1300 -height 60 /tb_clap_detector/device_under_test/background
add wave -label loud_count -radix unsigned /tb_clap_detector/device_under_test/loud_count

# Nhom ngo ra
add wave -divider "Output"
add wave -label level -radix unsigned -format Analog-Step -min 0 -max 1600 -height 80 /tb_clap_detector/level
add wave -label clap_detected /tb_clap_detector/clap_detected
add wave -label detect_count -radix unsigned /tb_clap_detector/detect_count

# Chay mo phong va thu phong vua toan bo song
run -all
wave zoom full
