# Tao thu vien lam viec va bien dich cac file
vlib work
vlog ../rtl/pi_controller.v
vlog tb_pi_controller.v
vsim work.tb_pi_controller

# Nhom ngo vao
add wave -divider "Input"
add wave -label enable /tb_pi_controller/enable
add wave -label setpoint -radix unsigned /tb_pi_controller/setpoint
add wave -label measured -radix unsigned -format Analog-Step -min 0 -max 3300 -height 80 /tb_pi_controller/measured
add wave -label wire_broken /tb_pi_controller/wire_broken

# Nhom tinh toan ben trong
add wave -divider "Internal"
add wave -label step -radix unsigned /tb_pi_controller/device_under_test/step
add wave -label error -radix decimal /tb_pi_controller/device_under_test/error
add wave -label integral -radix decimal /tb_pi_controller/device_under_test/integral
add wave -label lost_counter -radix unsigned /tb_pi_controller/device_under_test/lost_counter

# Nhom ngo ra
add wave -divider "Output"
add wave -label duty -radix unsigned -format Analog-Step -min 0 -max 1000 -height 80 /tb_pi_controller/duty
add wave -label control_lost /tb_pi_controller/control_lost

# Chay mo phong va thu phong vua toan bo song
run -all
wave zoom full