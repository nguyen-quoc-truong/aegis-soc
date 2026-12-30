# Tao thu vien lam viec va bien dich cac file
vlib work
vlog ../rtl/motor_button.v
vlog tb_motor_button.v
vsim work.tb_motor_button

# Nhom ngo vao
add wave -divider "Input"
add wave -label button /tb_motor_button/button
add wave -label pwm /tb_motor_button/pwm

# Nhom tinh toan ben trong
add wave -divider "Internal"
add wave -label level /tb_motor_button/device_under_test/level
add wave -label motor_running /tb_motor_button/device_under_test/motor_running
add wave -label stop /tb_motor_button/device_under_test/stop

# Nhom ngo ra
add wave -divider "Output"
add wave -label key_n /tb_motor_button/key_n
add wave -label pwm_output /tb_motor_button/pwm_output

# Chay mo phong va thu phong vua toan bo song
run -all
wave zoom full
