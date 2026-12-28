# Tao thu vien lam viec va bien dich cac file
vlib work
vlog ../rtl/ltc2308_spi_controller.v ../rtl/averager.v ../rtl/synchronous_fifo.v ../rtl/pwm_generator.v ../rtl/fault_controller.v ../rtl/sample_dma_writer.v ../rtl/aegis_data_acquisition_controller.v
vlog ltc2308_model.v
vlog tb_aegis_data_acquisition_controller.v
vsim work.tb_aegis_data_acquisition_controller

# Nhom clock va reset
add wave -divider "Clock and reset"
add wave -label clock /tb_aegis_data_acquisition_controller/clock
add wave -label reset_n /tb_aegis_data_acquisition_controller/reset_n

# Nhom Avalon
add wave -divider "Avalon"
add wave -label chip_select_n /tb_aegis_data_acquisition_controller/chip_select_n
add wave -label read_n /tb_aegis_data_acquisition_controller/read_n
add wave -label write_n /tb_aegis_data_acquisition_controller/write_n
add wave -label address -radix hexadecimal /tb_aegis_data_acquisition_controller/address
add wave -label write_data -radix hexadecimal /tb_aegis_data_acquisition_controller/write_data
add wave -label read_data -radix unsigned /tb_aegis_data_acquisition_controller/read_data
add wave -label read_second_cycle /tb_aegis_data_acquisition_controller/device_under_test/read_second_cycle

# Nhom ADC
add wave -divider "ADC"
add wave -label adc_convst /tb_aegis_data_acquisition_controller/adc_convst
add wave -label adc_sck /tb_aegis_data_acquisition_controller/adc_sck
add wave -label adc_sdi /tb_aegis_data_acquisition_controller/adc_sdi
add wave -label adc_sdo /tb_aegis_data_acquisition_controller/adc_sdo

# Nhom du lieu ben trong
add wave -divider "Internal"
add wave -label average_valid /tb_aegis_data_acquisition_controller/device_under_test/average_valid
add wave -label average_value -radix unsigned /tb_aegis_data_acquisition_controller/device_under_test/average_value
add wave -label fifo_count -radix unsigned /tb_aegis_data_acquisition_controller/device_under_test/fifo_count
add wave -label fault /tb_aegis_data_acquisition_controller/device_under_test/fault

# Nhom ngo ra
add wave -divider "Output"
add wave -label interrupt /tb_aegis_data_acquisition_controller/interrupt
add wave -label pwm -radix binary /tb_aegis_data_acquisition_controller/pwm

# Chay mo phong va thu phong vua toan bo song
run -all
wave zoom full