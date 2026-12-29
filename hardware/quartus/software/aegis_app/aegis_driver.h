#ifndef AEGIS_DRIVER_H //Chong include 2 lan
#define AEGIS_DRIVER_H

#include "aegis_data_acquisition_controller_registers.h" //Dia chi va bit thanh ghi

#define AEGIS_PWM_CHANNEL_COUNT 4 //So kenh PWM cua IP
#define AEGIS_ADC_MAXIMUM 4095 //Gia tri lon nhat cua ADC 12 bit, cung la mV lon nhat
#define AEGIS_DEFAULT_SAMPLE_DIVIDER 500 //Lay mau moi 10 us
#define AEGIS_DEFAULT_AVERAGE_EXPONENT 4 //Trung binh 16 mau
#define AEGIS_DEFAULT_PWM_PERIOD 1000 //1000 chu ky clock = 50 kHz
#define AEGIS_CLOCK_CYCLES_PER_MILLISECOND 50000 //Clock 50 MHz, dung de doi FAULT_TIME ra ms
#define AEGIS_NANOSECONDS_PER_CYCLE 20 //Clock 50 MHz
#define AEGIS_FIFO_DEPTH 256 //So phan tu cua FIFO trong IP
#define AEGIS_FAULT_SOURCE_MASK (AEGIS_STATUS_FAULT_HIGH|AEGIS_STATUS_FAULT_LOW|AEGIS_STATUS_FAULT_SOFTWARE|AEGIS_STATUS_FAULT_CONTROL|AEGIS_STATUS_FAULT_TONE|AEGIS_STATUS_FAULT_CURRENT) //6 bit nguon loi trong STATUS

typedef struct{ //Thong tin loi dau tien do IP chot lai
	unsigned int time; //FAULT_TIME, tinh bang chu ky clock tu luc reset
	unsigned int value; //FAULT_VALUE, mV, bang 0 neu la loi phan mem
	unsigned int source; //Cac bit AEGIS_STATUS_FAULT_HIGH, LOW, SOFTWARE
}aegis_fault_log;

void aegis_initialize(void); //Dua IP ve trang thai an toan: tat het, xoa loi, xoa FIFO, xoa co ngat
void aegis_enable(unsigned int flags); //Bat cac bit AEGIS_CONTROL_ADC_ENABLE, PWM_ENABLE, FAILSAFE_ENABLE
void aegis_disable(unsigned int flags); //Tat cac bit tuong tu
void aegis_configure_adc(unsigned int channel,unsigned int exponent); //Chon kenh ADC va so mu trung binh
void aegis_configure_scan(unsigned int second_channel,unsigned int exponent); //Doc luan phien kenh 0 va kenh thu hai
void aegis_dma_start(unsigned int base_address,unsigned int length_words); //DMA ghi mau tho vong quanh vung nho nay
void aegis_dma_stop(void); //Dung DMA, vi tri ghi quay ve 0
unsigned int aegis_dma_word_index(void); //Vi tri tu DMA sap ghi
unsigned int aegis_dma_lost_count(void); //Tong so mau DMA lam mat tu luc reset
void aegis_set_sample_divider(unsigned int cycles); //Doi chu ky lay mau, toi thieu 300
void aegis_set_pwm_period(unsigned int channel,unsigned int period); //Doi chu ky PWM cua 1 kenh
void aegis_set_pwm_duty(unsigned int channel,unsigned int duty); //Doi do rong xung cua 1 kenh
void aegis_set_thresholds(unsigned int high,unsigned int low); //Doi nguong loi, low bang 0 la tat nguong duoi
void aegis_read_thresholds(unsigned int *high,unsigned int *low); //Doc 2 nguong loi dang dung
int aegis_has_new_average(void); //Tra ve 1 neu co gia tri trung binh chua doc
unsigned int aegis_read_average(void); //Doc gia tri trung binh moi nhat (mV), xoa co NEW_AVERAGE
unsigned int aegis_read_raw_sample(unsigned int *channel); //Doc mau tho moi nhat, tra kenh qua con tro neu khac 0
unsigned int aegis_fifo_count(void); //So phan tu trong FIFO
unsigned int aegis_read_fifo(unsigned int *channel); //Lay 1 phan tu cu nhat ra khoi FIFO
unsigned int aegis_read_status(void); //Doc thanh ghi STATUS
int aegis_is_fault(void); //Tra ve 1 neu dang co loi
void aegis_read_fault_log(aegis_fault_log *log); //Doc thoi diem, gia tri va nguon loi
void aegis_raise_software_fault(void); //Tao loi phan mem, PWM bi cat neu bat fail-safe
void aegis_clear_fault(void); //Xoa loi, PWM chay lai neu dang bat
void aegis_enable_interrupts(unsigned int mask); //Ghi INTERRUPT_ENABLE
unsigned int aegis_read_interrupt_status(void); //Doc INTERRUPT_STATUS
void aegis_clear_interrupts(unsigned int mask); //Ghi 1 vao INTERRUPT_STATUS de xoa
unsigned int aegis_read_timestamp(void); //Doc bo dem thoi gian cua IP, chu ky clock
void aegis_configure_triple_scan(unsigned int second_channel,unsigned int third_channel,unsigned int exponent); //Doc theo thu tu 0, kenh hai, kenh ba, kenh hai
unsigned int aegis_read_pwm_duty(unsigned int channel); //Doc duty dang dung, kenh 0 tra ve duty cua PI phan cung neu dang bat
void aegis_set_pi_setpoint(unsigned int setpoint); //Diem dat cua PI phan cung, mV
void aegis_set_pi_gains(unsigned int proportional,unsigned int integral); //He so cua PI phan cung, nhan 1000 giong PI phan mem
void aegis_set_current_limit(unsigned int level); //Gioi han dong dien, tinh bang mV cua cam bien
void aegis_set_tone(unsigned int coefficient,unsigned int threshold); //He so tan so va nguong bien do cua bo nhan ra am
unsigned int aegis_read_current_level(void); //Dien ap trung binh cua cam bien dong, mV
unsigned int aegis_read_tone_level(void); //Bien do cua tan so can tim, mV

#endif
