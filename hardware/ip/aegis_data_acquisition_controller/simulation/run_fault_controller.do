# Tao thu vien lam viec va bien dich cac file
vlib work
vlog ../rtl/fault_controller.v
vlog tb_fault_controller.v
vsim work.tb_fault_controller

# Nhom clock va reset
add wave -divider "Clock and reset"
add wave -label clock          /tb_fault_controller/clock
add wave -label reset_n        /tb_fault_controller/reset_n

# Nhom ngo vao
add wave -divider "Input"
add wave -label average_valid  /tb_fault_controller/average_valid
add wave -label average        -radix unsigned /tb_fault_controller/average
add wave -label threshold_high -radix unsigned /tb_fault_controller/threshold_high
add wave -label threshold_low  -radix unsigned /tb_fault_controller/threshold_low
add wave -label software_fault /tb_fault_controller/software_fault
add wave -label clear          /tb_fault_controller/clear
add wave -label timestamp      -radix unsigned /tb_fault_controller/timestamp

# Nhom ngo ra
add wave -divider "Output"
add wave -label fault          /tb_fault_controller/fault
add wave -label fault_high     /tb_fault_controller/fault_high
add wave -label fault_low      /tb_fault_controller/fault_low
add wave -label fault_software /tb_fault_controller/fault_software
add wave -label fault_event    /tb_fault_controller/fault_event
add wave -label fault_time     -radix unsigned /tb_fault_controller/fault_time
add wave -label fault_value    -radix unsigned /tb_fault_controller/fault_value

# Chay mo phong va thu phong vua toan bo song
run -all
wave zoom full