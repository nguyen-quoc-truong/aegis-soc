# Tao thu vien lam viec va bien dich cac file
vlib work
vlog ../rtl/*.v
vlog tb_monitoring_unit.v
vsim work.tb_monitoring_unit

# Nhom tin hieu vao
add wave -divider "Input"
add wave -label voltage -format Analog-Step -min 0 -max 3300 -height 80 /tb_monitoring_unit/voltage
add wave -label motor_current -radix unsigned /tb_monitoring_unit/motor_current
add wave -label microphone_input -radix unsigned -format Analog-Step -min 600 -max 2700 -height 80 /tb_monitoring_unit/microphone_input
add wave -label wire_broken /tb_monitoring_unit/wire_broken

# Nhom khoi giam sat
add wave -divider "Monitoring unit"
add wave -label pi_duty -radix unsigned -format Analog-Step -min 0 -max 1000 -height 80 /tb_monitoring_unit/device_under_test/pi_duty
add wave -label tone_level -radix unsigned /tb_monitoring_unit/device_under_test/monitor/tone_level
add wave -label over_current /tb_monitoring_unit/device_under_test/monitor/over_current
add wave -label tone_detected /tb_monitoring_unit/device_under_test/monitor/tone_detected
add wave -label control_lost /tb_monitoring_unit/device_under_test/monitor/control_lost

# Nhom loi va ngo ra
add wave -divider "Fault and output"
add wave -label fault /tb_monitoring_unit/device_under_test/fault
add wave -label fault_sources -radix binary /tb_monitoring_unit/device_under_test/monitor_fault_sources
add wave -label pwm -radix binary /tb_monitoring_unit/pwm

# Chay mo phong va thu phong vua toan bo song
run -all
wave zoom full