#include "system.h" //DATA_ACQUISITION_CONTROLLER_BASE
#include "sys/alt_irq.h" //alt_irq_disable_all
#include "aegis_driver.h" //Khai bao ham cua driver

#define AEGIS_BASE DATA_ACQUISITION_CONTROLLER_BASE //Dia chi IP AEGIS
#define AEGIS_ENABLE_MASK (AEGIS_CONTROL_ADC_ENABLE|AEGIS_CONTROL_PWM_ENABLE|AEGIS_CONTROL_FAILSAFE_ENABLE|AEGIS_CONTROL_PI_ENABLE|AEGIS_CONTROL_TONE_ENABLE|AEGIS_CONTROL_CURRENT_ENABLE|AEGIS_CONTROL_FILTER_ENABLE) //7 bit bat tat giu gia tri trong CONTROL
#define AEGIS_FIRMWARE_GAIN_SCALE 1000 //He so trong firmware nhan 1000
#define AEGIS_HARDWARE_GAIN_SCALE 1024 //He so trong phan cung nhan 1024
#define AEGIS_HARDWARE_GAIN_MAXIMUM 65535 //He so trong phan cung co 16 bit
#define AEGIS_INTERRUPT_ALL (AEGIS_INTERRUPT_NEW_AVERAGE|AEGIS_INTERRUPT_FIFO_HALF_FULL|AEGIS_INTERRUPT_FAULT|AEGIS_INTERRUPT_DMA_HALF|AEGIS_INTERRUPT_DMA_FULL) //Ca 5 nguon ngat

static unsigned int read_enable_flags(void){ //Doc 7 bit bat tat hien tai trong CONTROL
	return AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_CONTROL)&AEGIS_ENABLE_MASK;
}

static void write_control(unsigned int enable_flags,unsigned int pulse_flags){ //Ghi CONTROL: 7 bit bat tat cong them bit xung tu xoa
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_CONTROL,(enable_flags&AEGIS_ENABLE_MASK)|pulse_flags);
}

static void change_control(unsigned int set_flags,unsigned int clear_flags,unsigned int pulse_flags){ //Doc CONTROL, doi vai bit roi ghi lai
	alt_irq_context context = alt_irq_disable_all(); //Ngat loi cung ghi CONTROL, neu chen vao giua thi bit no vua tat se bi bat lai
	write_control((read_enable_flags()|set_flags)&~clear_flags,pulse_flags);
	alt_irq_enable_all(context);
}

void aegis_initialize(void){
	unsigned int channel; //Bien chay cho 4 kenh PWM
	write_control(0,AEGIS_CONTROL_FAULT_CLEAR); //Tat het va xoa loi con sot lai
	aegis_dma_stop(); //DMA khong chay khi khoi dong
	aegis_set_sample_divider(AEGIS_DEFAULT_SAMPLE_DIVIDER); //Chu ky lay mau mac dinh
	aegis_configure_adc(0,AEGIS_DEFAULT_AVERAGE_EXPONENT); //Kenh 0, trung binh 16 mau
	for(channel = 0; channel<AEGIS_PWM_CHANNEL_COUNT; channel++){
		aegis_set_pwm_period(channel,AEGIS_DEFAULT_PWM_PERIOD); //Chu ky mac dinh
		aegis_set_pwm_duty(channel,0); //Duty 0
	}
	aegis_set_thresholds(AEGIS_ADC_MAXIMUM,0); //Tat ca 2 nguong
	aegis_enable_interrupts(0); //Tat ngat
	aegis_clear_interrupts(AEGIS_INTERRUPT_ALL); //Xoa co ngat con sot lai
	while(aegis_fifo_count()>0){ //Lay het phan tu cu trong FIFO
		aegis_read_fifo(0);
	}
}

void aegis_enable(unsigned int flags){
	change_control(flags,0,0); //Giu bit dang bat, them bit moi
}

void aegis_disable(unsigned int flags){
	change_control(0,flags,0); //Giu bit dang bat, bo bit can tat
}

void aegis_configure_adc(unsigned int channel,unsigned int exponent){
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_ADC_CONFIG,AEGIS_ADC_CONFIG_VALUE(channel,exponent)); //IP tu xoa bo trung binh khi ghi thanh ghi nay
}

void aegis_configure_scan(unsigned int second_channel,unsigned int exponent){
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_ADC_CONFIG,AEGIS_ADC_CONFIG_SCAN_VALUE(0,second_channel,exponent)); //Kenh 0 luon la kenh cua vong dieu khien
}

void aegis_dma_start(unsigned int base_address,unsigned int length_words){
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_DMA_BASE_ADDRESS,base_address); //Dat vung nho truoc khi bat
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_DMA_LENGTH,length_words);
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_DMA_CONTROL,AEGIS_DMA_ENABLE);
}

void aegis_dma_stop(void){
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_DMA_CONTROL,0);
}

unsigned int aegis_dma_word_index(void){
	return AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_DMA_WORD_INDEX);
}

unsigned int aegis_dma_lost_count(void){
	return AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_DMA_LOST_COUNT);
}

void aegis_set_sample_divider(unsigned int cycles){
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_SAMPLE_DIVIDER,cycles); //Nho hon 300 thi IP tu dung 300
}

void aegis_set_pwm_period(unsigned int channel,unsigned int period){
	if(channel<AEGIS_PWM_CHANNEL_COUNT){ //Bo qua kenh khong ton tai
		AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_PWM_PERIOD(channel),period);
	}
}

void aegis_set_pwm_duty(unsigned int channel,unsigned int duty){
	if(channel<AEGIS_PWM_CHANNEL_COUNT){ //Bo qua kenh khong ton tai
		AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_PWM_DUTY(channel),duty);
	}
}

void aegis_set_thresholds(unsigned int high,unsigned int low){
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_THRESHOLD_HIGH,high); //Loi khi trung binh lon hon high
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_THRESHOLD_LOW,low); //Loi khi trung binh nho hon low, 0 la tat
}

void aegis_read_thresholds(unsigned int *high,unsigned int *low){
	*high = AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_THRESHOLD_HIGH);
	*low = AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_THRESHOLD_LOW);
}

int aegis_has_new_average(void){
	return (aegis_read_status()&AEGIS_STATUS_NEW_AVERAGE)!=0; //1 neu co gia tri moi
}

unsigned int aegis_read_average(void){
	return AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_ADC_AVERAGE); //Doc ra cung xoa co NEW_AVERAGE
}

unsigned int aegis_read_raw_sample(unsigned int *channel){
	unsigned int word = AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_ADC_RAW_SAMPLE); //Bit 14:12 kenh, bit 11:0 gia tri
	if(channel!=0){ //Nguoi goi can biet kenh
		*channel = AEGIS_SAMPLE_CHANNEL(word);
	}
	return AEGIS_SAMPLE_VALUE(word);
}

unsigned int aegis_fifo_count(void){
	return AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_FIFO_COUNT);
}

unsigned int aegis_read_fifo(unsigned int *channel){
	unsigned int word = AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_FIFO_DATA); //Moi lan doc lay ra dung 1 phan tu
	if(channel!=0){ //Nguoi goi can biet kenh
		*channel = AEGIS_SAMPLE_CHANNEL(word);
	}
	return AEGIS_SAMPLE_VALUE(word);
}

unsigned int aegis_read_status(void){
	return AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_STATUS);
}

int aegis_is_fault(void){
	return (aegis_read_status()&AEGIS_STATUS_FAULT)!=0; //1 neu dang loi
}

void aegis_read_fault_log(aegis_fault_log *log){
	log->source = aegis_read_status()&AEGIS_FAULT_SOURCE_MASK; //Nguon loi
	log->time = AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_FAULT_TIME); //Thoi diem loi dau tien
	log->value = AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_FAULT_VALUE); //Gia tri luc loi dau tien
}

void aegis_raise_software_fault(void){
	change_control(0,0,AEGIS_CONTROL_SOFTWARE_FAULT); //Giu bit bat tat, them xung loi
}

void aegis_clear_fault(void){
	change_control(0,0,AEGIS_CONTROL_FAULT_CLEAR); //Giu bit bat tat, them xung xoa loi
}

void aegis_enable_interrupts(unsigned int mask){
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_INTERRUPT_ENABLE,mask);
}

unsigned int aegis_read_interrupt_status(void){
	return AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_INTERRUPT_STATUS);
}

void aegis_clear_interrupts(unsigned int mask){
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_INTERRUPT_STATUS,mask); //Write-one-to-clear: bit nao ghi 1 thi bit do bi xoa
}

unsigned int aegis_read_timestamp(void){
	return AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_TIMESTAMP);
}

void aegis_configure_triple_scan(unsigned int second_channel,unsigned int third_channel,unsigned int exponent){
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_ADC_CONFIG,AEGIS_ADC_CONFIG_TRIPLE_SCAN_VALUE(0,second_channel,third_channel,exponent)); //Kenh hai duoc do nhieu gap doi 2 kenh kia
}

unsigned int aegis_read_pwm_duty(unsigned int channel){
	return AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_PWM_DUTY(channel));
}

void aegis_set_pi_setpoint(unsigned int setpoint){
	unsigned int word = AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_PI_SETPOINT); //Bit 27:16 la gioi han dong dien, phai giu nguyen
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_PI_SETPOINT,(word&0x0FFF0000)|(setpoint&0xFFF));
}

static unsigned int convert_gain(unsigned int gain){ //Doi he so nhan 1000 sang nhan 1024, co lam tron
	unsigned int result = (gain*AEGIS_HARDWARE_GAIN_SCALE + AEGIS_FIRMWARE_GAIN_SCALE/2)/AEGIS_FIRMWARE_GAIN_SCALE;
	if(result>AEGIS_HARDWARE_GAIN_MAXIMUM){ //Phan cung chi co 16 bit
		result = AEGIS_HARDWARE_GAIN_MAXIMUM;
	}
	return result;
}

void aegis_set_pi_gains(unsigned int proportional,unsigned int integral){
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_PI_GAINS,(convert_gain(integral)<<16)|convert_gain(proportional)); //Bit 31:16 Ki, bit 15:0 Kp
}

void aegis_set_current_limit(unsigned int level){
	unsigned int word = AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_PI_SETPOINT); //Bit 11:0 la diem dat, phai giu nguyen
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_PI_SETPOINT,(word&0xFFF)|((level&0xFFF)<<16));
}

void aegis_set_tone(unsigned int coefficient,unsigned int threshold){
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_TONE_CONFIG,(threshold<<16)|(coefficient&0xFFFF)); //Bit 31:16 nguong, bit 15:0 he so
}

unsigned int aegis_read_current_level(void){
	return (AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_MONITOR)>>16)&0xFFF; //Bit 27:16
}

unsigned int aegis_read_tone_level(void){
	return AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_MONITOR)&0xFFFF; //Bit 15:0
}
