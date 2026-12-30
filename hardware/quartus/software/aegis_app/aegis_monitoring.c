#include "sys/alt_irq.h" //alt_irq_disable_all
#include "aegis_driver.h" //Driver IP AEGIS
#include "aegis_control.h" //CONTROL_CHANNEL, control_get_milliseconds
#include "aegis_monitoring.h" //Khai bao cua module nay

#define MONITORING_SAMPLE_DIVIDER 300 //Mau moi 6 us, micro duoc do moi 12 us
#define MONITORING_SCAN_LENGTH 4 //Thu tu doc: kenh 0, 1, 2, 1
#define MONITORING_SETTLE_MILLISECONDS 5 //Cho ket qua cua cau hinh cu ra het
#define MONITORING_CALIBRATION_COUNT 32 //So lan doc de tinh muc 0 A
#define MONITORING_ZERO_MINIMUM 2000 //Muc 0 A binh thuong la khoang 2500 mV
#define MONITORING_ZERO_MAXIMUM 3000 //Ngoai khoang nay la chua cam cam bien
#define MONITORING_MILLIVOLTS_PER_AMPERE 185 //Do nhay cua ACS712 05B
#define MONITORING_DEFAULT_CURRENT_LIMIT 1000 //mA
#define MONITORING_DEFAULT_TONE_FREQUENCY 1000 //Hz
#define MONITORING_TONE_DISABLED 0xFFFF //Nguong khong bao gio dat toi
#define MONITORING_DEFAULT_MOTOR_DUTY 400 //Duty khi bat bang nut nhan lan dau, phan nghin
#define MONITORING_LOST_DUTY_MINIMUM 200 //Duoi 20 % thi dong qua nho, khong kiem tra mat dong
#define MONITORING_LOST_SAMPLES 512 //Trung binh 512 lan doc, khoang 0,5 giay, de bo nhieu cua ACS712
#define MONITORING_CYCLES_PER_SECOND 50000000 //Clock 50 MHz

static int active = 0; //1 khi dang doc 3 kenh
static int filter_enabled = 0; //1 khi bat bo loc FIR
static int sensor_present = 0; //1 khi thay cam bien dong
static unsigned int zero_level = 0; //Dien ap cam bien luc dong bang 0, mV
static unsigned int current_limit = MONITORING_DEFAULT_CURRENT_LIMIT; //mA
static volatile unsigned int motor_target = 0; //Duty can dat, phan nghin
static volatile unsigned int motor_duty = 0; //Duty dang chay, phan nghin
static unsigned int button_duty = MONITORING_DEFAULT_MOTOR_DUTY; //Duty dung lan truoc, phan nghin
static volatile unsigned int minimum_current = 0; //mA, 0 la khong kiem tra mat dong
static unsigned int lost_sum = 0; //Tong cac lan doc cam bien dong
static unsigned int lost_count = 0; //So lan da doc
static const char *sound_name = "TONE"; //Ten loi am thanh

static void wait_milliseconds(unsigned int duration){ //Cho, vong dieu khien van chay trong ngat timer
	unsigned int start = control_get_milliseconds(); //Thoi diem bat dau
	while(control_get_milliseconds() - start<duration){
	}
}

static unsigned int calculate_tone_coefficient(unsigned int frequency){ //2 x cos(goc) x 16384, tinh bang chuoi Taylor vi CPU khong co so thuc
	unsigned int angle = frequency*49414/10000; //Goc moi mau = 2 x pi x tan so x 12 us, nhan 65536
	unsigned int square = (angle*angle)>>16; //Goc binh phuong, nhan 65536
	unsigned int fourth = (square*square)>>16; //Goc mu 4
	unsigned int sixth = (fourth*square)>>16; //Goc mu 6
	return (65536 - square/2 + fourth/24 - sixth/720)/2; //cos = 1 - x2/2 + x4/24 - x6/720
}

static void write_current_limit(void){ //Doi mA sang mV cua cam bien roi ghi xuong phan cung
	aegis_set_current_limit(zero_level + current_limit*MONITORING_MILLIVOLTS_PER_AMPERE/1000);
}

static void calibrate_current(void){ //Do muc 0 A luc dong co dung
	unsigned int sum = 0; //Tong cac lan doc
	int index; //Bien chay
	for(index = 0; index<MONITORING_CALIBRATION_COUNT; index++){
		wait_milliseconds(1); //Moi 1 ms co gia tri trung binh moi
		sum = sum + aegis_read_current_level();
	}
	zero_level = sum/MONITORING_CALIBRATION_COUNT;
	sensor_present = (zero_level>=MONITORING_ZERO_MINIMUM && zero_level<=MONITORING_ZERO_MAXIMUM);
}

void monitoring_initialize(void){
	aegis_disable(AEGIS_CONTROL_TONE_ENABLE|AEGIS_CONTROL_CURRENT_ENABLE|AEGIS_CONTROL_FILTER_ENABLE); //Tat het
	aegis_set_pwm_period(MONITORING_MOTOR_PWM_CHANNEL,MONITORING_MOTOR_PWM_PERIOD); //20 kHz, tai nguoi khong nghe thay
	aegis_set_pwm_duty(MONITORING_MOTOR_PWM_CHANNEL,0); //Dong co dung
	aegis_set_current_limit(AEGIS_ADC_MAXIMUM); //Chua gioi han
	monitoring_set_tone(MONITORING_DEFAULT_TONE_FREQUENCY,0); //Chi do, khong bao loi
}

void monitoring_start(void){
	aegis_disable(AEGIS_CONTROL_CURRENT_ENABLE); //Chua so sanh trong luc do muc 0 A
	active = 1;
	monitoring_restore_sampling(); //Chuyen sang doc 3 kenh
	wait_milliseconds(MONITORING_SETTLE_MILLISECONDS);
	calibrate_current();
	aegis_enable(AEGIS_CONTROL_TONE_ENABLE); //Bat dau do bien do am
	if(sensor_present){ //Co cam bien moi bat bao ve qua dong
		write_current_limit();
		aegis_enable(AEGIS_CONTROL_CURRENT_ENABLE);
	}
}

void monitoring_stop(void){
	monitoring_stop_motor();
	aegis_disable(AEGIS_CONTROL_TONE_ENABLE|AEGIS_CONTROL_CURRENT_ENABLE);
	active = 0;
	monitoring_restore_sampling(); //Ve doc 1 kenh
}

int monitoring_is_active(void){
	return active;
}

int monitoring_set_motor_duty(unsigned int duty){
	alt_irq_context context; //Trang thai ngat truoc khi tat
	int result = -1; //Mac dinh la khong cho phep
	context = alt_irq_disable_all(); //Ngat loi khong duoc chen giua luc kiem tra va luc dat duty
	if(active && aegis_is_fault()==0){
		motor_target = duty; //Ngat timer se tang dan toi gia tri nay
		if(duty!=0){
			button_duty = duty; //Lan sau nhan nut thi chay lai voi duty nay
		}
		result = 0;
	}
	alt_irq_enable_all(context);
	return result;
}

void monitoring_stop_motor(void){
	alt_irq_context context = alt_irq_disable_all(); //Ngat timer khong duoc ghi duty cu de len
	motor_target = 0;
	motor_duty = 0;
	aegis_set_pwm_duty(MONITORING_MOTOR_PWM_CHANNEL,0);
	alt_irq_enable_all(context);
}

void monitoring_motor_tick(void){
	if(motor_duty==motor_target){ //Da toi dich
		return;
	}
	if(motor_duty<motor_target){
		motor_duty = motor_duty + 1; //Khoi dong mem: moi 1 ms tang 0,1 %, de dong khoi dong khong vot len
	}
	else{
		motor_duty = motor_target; //Giam thi giam ngay
	}
	aegis_set_pwm_duty(MONITORING_MOTOR_PWM_CHANNEL,motor_duty*(MONITORING_MOTOR_PWM_PERIOD/100)/10); //Phan nghin doi ra chu ky clock
}

unsigned int monitoring_get_motor_duty(void){
	return motor_duty;
}

int monitoring_motor_is_on(void){
	return motor_target!=0;
}

void monitoring_toggle_motor(void){
	if(monitoring_motor_is_on()){ //Dang chay: phan cung da cat PWM, gio dua duty ve 0
		monitoring_stop_motor();
		return;
	}
	if(active==0){ //Chua doc cam bien dong thi bat len truoc
		monitoring_start();
	}
	monitoring_set_motor_duty(button_duty); //Khoi dong mem
}

void monitoring_set_minimum_current(unsigned int milliamperes){
	minimum_current = milliamperes;
}

int monitoring_current_is_lost(void){
	unsigned int sum; //Tong cua 512 lan doc
	if(minimum_current==0 || sensor_present==0 || motor_duty<MONITORING_LOST_DUTY_MINIMUM || motor_duty!=motor_target){ //Khong can kiem tra, hoac dong co dang tang toc
		lost_sum = 0;
		lost_count = 0;
		return 0;
	}
	lost_sum = lost_sum + aegis_read_current_level();
	lost_count = lost_count + 1;
	if(lost_count<MONITORING_LOST_SAMPLES){ //Chua du 0,5 giay
		return 0;
	}
	sum = lost_sum;
	lost_sum = 0;
	lost_count = 0;
	return sum<zero_level*MONITORING_LOST_SAMPLES + minimum_current*MONITORING_MILLIVOLTS_PER_AMPERE*MONITORING_LOST_SAMPLES/1000; //So tong voi tong, khong can phep chia trong ngat
}

void monitoring_set_current_limit(unsigned int milliamperes){
	current_limit = milliamperes;
	if(active && sensor_present){ //Chua do muc 0 A thi de monitoring_start ghi
		write_current_limit();
	}
}

unsigned int monitoring_get_current(void){
	unsigned int level; //Dien ap cam bien, mV
	if(active==0 || sensor_present==0){ //Khong co gi de do
		return 0;
	}
	level = aegis_read_current_level();
	if(level<=zero_level){ //Nhieu quanh muc 0 A
		return 0;
	}
	return (level - zero_level)*1000/MONITORING_MILLIVOLTS_PER_AMPERE;
}

void monitoring_set_tone(unsigned int frequency,unsigned int threshold){
	if(threshold==0){ //Chi do bien do, khong bao loi
		threshold = MONITORING_TONE_DISABLED;
	}
	sound_name = "TONE";
	aegis_set_tone(calculate_tone_coefficient(frequency),threshold);
}

void monitoring_set_clap(unsigned int threshold){
	if(threshold==0){ //Chi do bien do, khong bao loi
		threshold = MONITORING_TONE_DISABLED;
	}
	sound_name = "CLAP";
	aegis_set_tone(0,threshold); //He so 0: phan cung chuyen sang nghe tieng vo tay
}

const char *monitoring_get_sound_name(void){
	return sound_name;
}

unsigned int monitoring_get_tone_level(void){
	if(active==0){ //Khong doc micro
		return 0;
	}
	return aegis_read_tone_level();
}

void monitoring_set_filter(int enable){
	filter_enabled = enable;
	if(enable){
		aegis_enable(AEGIS_CONTROL_FILTER_ENABLE);
	}
	else{
		aegis_disable(AEGIS_CONTROL_FILTER_ENABLE);
	}
}

void monitoring_prepare_recording(unsigned int channel){
	aegis_set_sample_divider(MONITORING_SAMPLE_DIVIDER);
	if(active && channel==MONITORING_MICROPHONE_CHANNEL){ //Ghi micro: van do dong dien nen bao ve qua dong khong bi ngung
		aegis_configure_triple_scan(channel,MONITORING_CURRENT_CHANNEL,AEGIS_DEFAULT_AVERAGE_EXPONENT);
		return;
	}
	if(channel!=MONITORING_MICROPHONE_CHANNEL){ //Bo loc va bo nhan ra am chi danh cho micro
		aegis_disable(AEGIS_CONTROL_FILTER_ENABLE|AEGIS_CONTROL_TONE_ENABLE);
	}
	aegis_configure_scan(channel,AEGIS_DEFAULT_AVERAGE_EXPONENT); //Kenh 0 van cap cho vong dieu khien
}

void monitoring_restore_sampling(void){
	if(active){
		aegis_set_sample_divider(MONITORING_SAMPLE_DIVIDER);
		aegis_configure_triple_scan(MONITORING_MICROPHONE_CHANNEL,MONITORING_CURRENT_CHANNEL,AEGIS_DEFAULT_AVERAGE_EXPONENT);
		aegis_enable(AEGIS_CONTROL_TONE_ENABLE);
	}
	else{
		aegis_set_sample_divider(AEGIS_DEFAULT_SAMPLE_DIVIDER);
		aegis_configure_adc(CONTROL_CHANNEL,AEGIS_DEFAULT_AVERAGE_EXPONENT);
	}
	monitoring_set_filter(filter_enabled); //Bat lai neu RECORD vua tam tat
}

unsigned int monitoring_get_average_period(void){
	if(active){ //Kenh 0 chi duoc do 1 trong 4 luot
		return MONITORING_SAMPLE_DIVIDER*MONITORING_SCAN_LENGTH*(1<<AEGIS_DEFAULT_AVERAGE_EXPONENT)*AEGIS_NANOSECONDS_PER_CYCLE;
	}
	return AEGIS_DEFAULT_SAMPLE_DIVIDER*(1<<AEGIS_DEFAULT_AVERAGE_EXPONENT)*AEGIS_NANOSECONDS_PER_CYCLE;
}

void monitoring_hang(unsigned int seconds){
	unsigned int start; //Thoi diem bat dau treo, chu ky clock
	alt_irq_context context = alt_irq_disable_all(); //Khong con ngat nao chay, giong CPU bi treo
	start = aegis_read_timestamp();
	while(aegis_read_timestamp() - start<seconds*MONITORING_CYCLES_PER_SECOND){ //Phan cung van tu chay
	}
	control_advance_milliseconds(seconds*1000); //Ngat timer da nghi suot thoi gian nay, bu lai de moc thoi gian van dung
	alt_irq_enable_all(context); //Song lai
}
