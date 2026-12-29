#include "system.h" //DATA_ACQUISITION_CONTROLLER_BASE
#include "aegis_driver.h" //Khai bao ham cua driver

#define AEGIS_BASE DATA_ACQUISITION_CONTROLLER_BASE //Dia chi IP AEGIS
#define AEGIS_ENABLE_MASK (AEGIS_CONTROL_ADC_ENABLE|AEGIS_CONTROL_PWM_ENABLE|AEGIS_CONTROL_FAILSAFE_ENABLE) //3 bit bat tat giu gia tri trong CONTROL
#define AEGIS_INTERRUPT_ALL (AEGIS_INTERRUPT_NEW_AVERAGE|AEGIS_INTERRUPT_FIFO_HALF_FULL|AEGIS_INTERRUPT_FAULT|AEGIS_INTERRUPT_DMA_HALF|AEGIS_INTERRUPT_DMA_FULL) //Ca 5 nguon ngat

static unsigned int read_enable_flags(void){ //Doc 3 bit bat tat hien tai trong CONTROL
	return AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_CONTROL)&AEGIS_ENABLE_MASK;
}

static void write_control(unsigned int enable_flags,unsigned int pulse_flags){ //Ghi CONTROL: 3 bit bat tat cong them bit xung tu xoa
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_CONTROL,(enable_flags&AEGIS_ENABLE_MASK)|pulse_flags);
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
	write_control(read_enable_flags()|flags,0); //Giu bit dang bat, them bit moi
}

void aegis_disable(unsigned int flags){
	write_control(read_enable_flags()&~flags,0); //Giu bit dang bat, bo bit can tat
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
	write_control(read_enable_flags(),AEGIS_CONTROL_SOFTWARE_FAULT); //Giu bit bat tat, them xung loi
}

void aegis_clear_fault(void){
	write_control(read_enable_flags(),AEGIS_CONTROL_FAULT_CLEAR); //Giu bit bat tat, them xung xoa loi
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
