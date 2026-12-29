# Tao thu vien lam viec va bien dich cac file
vlib work
vlog ../rtl/tone_detector.v
vlog tb_tone_detector.v
vsim work.tb_tone_detector

# Nhom ngo vao
add wave -divider "Input"
add wave -label frequency -radix unsigned /tb_tone_detector/frequency
add wave -label amplitude -radix unsigned /tb_tone_detector/amplitude
add wave -label sample -radix unsigned -format Analog-Step -min 600 -max 2700 -height 80 /tb_tone_detector/sample

# Nhom tinh toan ben trong
add wave -divider "Internal"
add wave -label state -radix unsigned /tb_tone_detector/device_under_test/state
add wave -label detect_counter -radix unsigned /tb_tone_detector/device_under_test/detect_counter

# Nhom ngo ra
add wave -divider "Output"
add wave -label level -radix unsigned -format Analog-Step -min 0 -max 550 -height 80 /tb_tone_detector/level
add wave -label tone_detected /tb_tone_detector/tone_detected
add wave -label detect_count -radix unsigned /tb_tone_detector/detect_count

# Chay mo phong va thu phong vua toan bo song
run -all
wave zoom full