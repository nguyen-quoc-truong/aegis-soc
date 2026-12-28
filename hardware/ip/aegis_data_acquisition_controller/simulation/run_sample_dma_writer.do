vlib work
vlog ../rtl/sample_dma_writer.v
vlog tb_sample_dma_writer.v
vsim work.tb_sample_dma_writer

add wave -divider "Clock and reset"
add wave -label clock /tb_sample_dma_writer/clock
add wave -label reset_n /tb_sample_dma_writer/reset_n

add wave -divider "Input"
add wave -label enable /tb_sample_dma_writer/enable
add wave -label sample_valid /tb_sample_dma_writer/sample_valid
add wave -label sample_value -radix unsigned /tb_sample_dma_writer/sample_value

add wave -divider "Avalon master"
add wave -label master_write_n /tb_sample_dma_writer/master_write_n
add wave -label wait_request /tb_sample_dma_writer/wait_request
add wave -label master_address -radix hexadecimal /tb_sample_dma_writer/master_address
add wave -label master_write_data -radix hexadecimal /tb_sample_dma_writer/master_write_data

add wave -divider "Status"
add wave -label word_index -radix unsigned /tb_sample_dma_writer/word_index
add wave -label half_event /tb_sample_dma_writer/half_event
add wave -label full_event /tb_sample_dma_writer/full_event
add wave -label lost_count -radix unsigned /tb_sample_dma_writer/lost_count

run -all
wave zoom full