# Tao thu vien lam viec va bien dich cac file
vlib work
vlog ../rtl/ltc2308_spi_controller.v ../rtl/averager.v ../rtl/synchronous_fifo.v ../rtl/pwm_generator.v ../rtl/fault_controller.v ../rtl/sample_dma_writer.v ../rtl/aegis_data_acquisition_controller.v
vlog ltc2308_model.v
vlog tb_aegis_dma.v
vsim work.tb_aegis_dma

# Nhom ADC
add wave -divider "ADC"
add wave -label adc_convst /tb_aegis_dma/adc_convst
add wave -label spi_channel -radix unsigned /tb_aegis_dma/device_under_test/spi_channel
add wave -label spi_sample -radix unsigned /tb_aegis_dma/device_under_test/spi_sample
add wave -label spi_done /tb_aegis_dma/device_under_test/spi_done

# Nhom Avalon master
add wave -divider "Avalon master"
add wave -label master_write_n /tb_aegis_dma/master_write_n
add wave -label master_wait_request /tb_aegis_dma/master_wait_request
add wave -label master_address -radix hexadecimal /tb_aegis_dma/master_address
add wave -label master_write_data -radix hexadecimal /tb_aegis_dma/master_write_data

# Nhom trang thai
add wave -divider "Status"
add wave -label dma_word_index -radix unsigned /tb_aegis_dma/device_under_test/dma_word_index
add wave -label interrupt /tb_aegis_dma/interrupt
add wave -label average_value -radix unsigned /tb_aegis_dma/device_under_test/average_value

# Chay mo phong va thu phong vua toan bo song
run -all
wave zoom full