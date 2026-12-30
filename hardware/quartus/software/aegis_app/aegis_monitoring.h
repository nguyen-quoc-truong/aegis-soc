#ifndef AEGIS_MONITORING_H //Chong include 2 lan
#define AEGIS_MONITORING_H

#define MONITORING_MICROPHONE_CHANNEL 1 //ADC_IN1: micro MAX4466
#define MONITORING_CURRENT_CHANNEL 2 //ADC_IN2: cam bien dong ACS712 05B
#define MONITORING_MOTOR_PWM_CHANNEL 1 //GPIO_1: dieu khien dong co
#define MONITORING_MOTOR_PWM_PERIOD 2500 //2500 chu ky clock = 20 kHz
#define MONITORING_MOTOR_DUTY_MAXIMUM 800 //Phan nghin, khong cho qua ap dong co 6 V
#define MONITORING_TONE_FREQUENCY_MINIMUM 200 //Hz
#define MONITORING_TONE_FREQUENCY_MAXIMUM 6000 //Hz
#define MONITORING_TONE_THRESHOLD_MAXIMUM 2000 //mV
#define MONITORING_CURRENT_LIMIT_MINIMUM 100 //mA
#define MONITORING_CURRENT_LIMIT_MAXIMUM 4000 //mA
#define MONITORING_CLAP_THRESHOLD_MAXIMUM 1600 //mV, micro 3,3 V chi dao dong duoc 1650 mV
#define MONITORING_MINIMUM_CURRENT_MAXIMUM 1000 //mA
#define MONITORING_HANG_SECONDS_MAXIMUM 20 //Thoi gian gia lap CPU treo dai nhat

void monitoring_initialize(void); //Dua cac tinh nang moi ve trang thai tat
void monitoring_start(void); //Bat doc 3 kenh, do muc 0 A cua cam bien dong, dong co phai dang dung
void monitoring_stop(void); //Dung dong co, ve lai doc 1 kenh nhu cu
int monitoring_is_active(void); //Tra ve 1 neu dang doc 3 kenh
int monitoring_set_motor_duty(unsigned int duty); //Duty dong co, phan nghin, tra ve -1 neu dang loi hoac chua bat giam sat
void monitoring_stop_motor(void); //Cat dong co ngay, goi duoc trong ham ngat
void monitoring_motor_tick(void); //Tang duty tu tu, goi moi 1 ms trong ngat timer
unsigned int monitoring_get_motor_duty(void); //Duty dang chay, phan nghin
int monitoring_motor_is_on(void); //Tra ve 1 neu dong co dang duoc cap duty
void monitoring_toggle_motor(void); //Bat tat dong co bang nut MKE-M02, bat lai voi duty dung lan truoc
void monitoring_set_minimum_current(unsigned int milliamperes); //Dong nho nhat khi dong co chay, 0 la khong kiem tra
int monitoring_current_is_lost(void); //Goi moi 1 ms trong ngat timer, tra ve 1 neu cap PWM ma khong co dong
void monitoring_set_clap(unsigned int threshold); //Nghe tieng vo tay thay cho tan so, nguong mV, 0 la chi do
const char *monitoring_get_sound_name(void); //Ten loi am thanh: TONE hoac CLAP
void monitoring_set_current_limit(unsigned int milliamperes); //Doi gioi han dong dien
unsigned int monitoring_get_current(void); //Dong dien dong co, mA
void monitoring_set_tone(unsigned int frequency,unsigned int threshold); //Tan so can tim va nguong mV, nguong 0 la chi do, khong bao loi
unsigned int monitoring_get_tone_level(void); //Bien do cua tan so can tim, mV
void monitoring_set_filter(int enable); //Bat tat bo loc FIR cua micro
void monitoring_prepare_recording(unsigned int channel); //Cau hinh ADC truoc khi RECORD hoac STREAM
void monitoring_restore_sampling(void); //Tra lai cau hinh ADC sau RECORD, STREAM, BENCHMARK, REACTION
unsigned int monitoring_get_average_period(void); //Khoang cach giua 2 gia tri trung binh cua kenh 0, ns
void monitoring_hang(unsigned int seconds); //Gia lap CPU treo: tat het ngat va dung im

#endif
