#include "system.h" //CONTROL_TIMER_BASE, CONTROL_TIMER_IRQ
#include "sys/alt_irq.h" //alt_ic_isr_register
#include "altera_avalon_timer_regs.h" //Macro thanh ghi timer
#include "aegis_driver.h" //Driver IP AEGIS
#include "aegis_monitoring.h" //Dong co
#include "aegis_control.h" //Khai bao cua module nay

#define CONTROL_OUTPUT_MAXIMUM AEGIS_DEFAULT_PWM_PERIOD //Duty lon nhat bang chu ky PWM
#define CONTROL_INTEGRAL_MAXIMUM (CONTROL_OUTPUT_MAXIMUM*CONTROL_GAIN_SCALE) //Tich phan lon nhat, ung voi duty 1000
#define CONTROL_SILENT_MILLISECONDS 10 //ADC im lang 10 ms la hong
#define CONTROL_LOST_ERROR 200 //Sai so tu 200 mV tro len moi tinh la mat dieu khien, giong PI phan cung
#define CONTROL_LOST_MILLISECONDS 100 //Keo dai 100 ms, giong PI phan cung

static volatile int running = 0; //1 khi vong dieu khien dang chay
static volatile unsigned int setpoint = CONTROL_DEFAULT_SETPOINT; //Diem dat, mV
static volatile int hardware_mode = 0; //1 khi PI do phan cung tinh, CPU chi doc duty de hien thi
static volatile int proportional_gain = CONTROL_DEFAULT_PROPORTIONAL_GAIN; //Kp nhan 1000
static volatile int integral_gain = CONTROL_DEFAULT_INTEGRAL_GAIN; //Ki nhan 1000
static volatile int integral = 0; //Tong tich phan, da nhan 1000
static volatile unsigned int measured = 0; //Gia tri do moi nhat, mV
static volatile unsigned int duty = 0; //Duty hien tai, phan nghin
static volatile unsigned int milliseconds = 0; //Bo dem thoi gian, tang moi lan ngat
static volatile unsigned int silent_count = 0; //So ms lien tiep khong co gia tri ADC moi
static volatile unsigned int lost_count = 0; //So ms lien tiep duty da cham gioi han ma dien ap van sai
static const char *volatile fault_name = "SOFTWARE"; //Ten loi do firmware bao

static void report_fault(const char *name){ //Bao loi cho phan cung cat PWM, nho ten loi de hien thi
	fault_name = name;
	aegis_raise_software_fault();
}

static void control_timer_interrupt(void *context){ //Ham xu ly ngat timer, chay moi 1 ms
	int error; //Sai so, mV
	int output; //Duty tinh duoc truoc khi gioi han
	IOWR_ALTERA_AVALON_TIMER_STATUS(CONTROL_TIMER_BASE,0); //Xoa co ngat cua timer
	milliseconds = milliseconds + 1; //Them 1 ms
	if(aegis_has_new_average()){ //Phai doc co truoc khi doc gia tri, vi doc gia tri se xoa co
		silent_count = 0;
	}
	else{
		silent_count = silent_count + 1; //Binh thuong moi 1 ms co it nhat 2 gia tri moi
	}
	measured = aegis_read_average(); //Doc dien ap trung binh moi nhat
	if(aegis_is_fault()){ //Phan cung da cat PWM
		control_stop(); //Dung vong dieu khien va dong co
	}
	monitoring_motor_tick(); //Khoi dong mem cho dong co
	if(monitoring_current_is_lost()){ //Dang cap PWM ma khong co dong: day dong co dut hoac mat nguon dong co
		report_fault("OPEN");
	}
	if((running || monitoring_motor_is_on()) && silent_count>=CONTROL_SILENT_MILLISECONDS){ //ADC ngung tra ket qua: gia tri dang co la gia tri cu, khong duoc dung
		report_fault("ADC");
		return;
	}
	if(running==0){ //Khong dieu khien: duty 0, xoa tich phan
		integral = 0;
		duty = 0;
		aegis_set_pwm_duty(CONTROL_CHANNEL,0);
		return;
	}
	if(hardware_mode){ //Phan cung da tinh va ghi duty
		duty = aegis_read_pwm_duty(CONTROL_CHANNEL); //Chi doc de hien thi
		return;
	}
	error = (int)setpoint - (int)measured; //Duong la dien ap con thap
	output = (proportional_gain*error + integral)/CONTROL_GAIN_SCALE; //PI: thanh phan ty le cong tich phan
	if((output<CONTROL_OUTPUT_MAXIMUM || error<0) && (output>0 || error>0)){ //Chong bao hoa: chi cong don khi khong day output ra ngoai gioi han
		integral = integral + integral_gain*error;
	}
	if(integral>CONTROL_INTEGRAL_MAXIMUM){ //Gioi han tren cua tich phan
		integral = CONTROL_INTEGRAL_MAXIMUM;
	}
	if(integral<0){ //Duty khong am nen tich phan cung khong am
		integral = 0;
	}
	if(output>CONTROL_OUTPUT_MAXIMUM){ //Gioi han duty
		output = CONTROL_OUTPUT_MAXIMUM;
	}
	if(output<0){
		output = 0;
	}
	duty = output; //Luu de doc ra ngoai
	aegis_set_pwm_duty(CONTROL_CHANNEL,duty); //Ghi duty moi ra PWM
	if((output>=CONTROL_OUTPUT_MAXIMUM && error>=CONTROL_LOST_ERROR) || (output<=0 && error<=-CONTROL_LOST_ERROR)){ //Da mo het hoac tat het ma dien ap van sai nhieu
		lost_count = lost_count + 1;
	}
	else{
		lost_count = 0;
	}
	if(lost_count>=CONTROL_LOST_MILLISECONDS){ //Day ADC ho, day PWM dut hoac qua tai
		report_fault("CONTROL");
	}
}

void control_initialize(void){
	aegis_set_pi_setpoint(setpoint); //Nap gia tri mac dinh cho PI phan cung
	aegis_set_pi_gains(proportional_gain,integral_gain);
	alt_ic_isr_register(CONTROL_TIMER_IRQ_INTERRUPT_CONTROLLER_ID,CONTROL_TIMER_IRQ,control_timer_interrupt,0,0); //Dang ky ham xu ly ngat IRQ 1
	IOWR_ALTERA_AVALON_TIMER_STATUS(CONTROL_TIMER_BASE,0); //Xoa co ngat con sot
	IOWR_ALTERA_AVALON_TIMER_CONTROL(CONTROL_TIMER_BASE,ALTERA_AVALON_TIMER_CONTROL_ITO_MSK|ALTERA_AVALON_TIMER_CONTROL_CONT_MSK|ALTERA_AVALON_TIMER_CONTROL_START_MSK); //Cho phep ngat, chay lien tuc, bat dau dem
}

int control_start(void){
	if(aegis_is_fault()){ //Khong cho chay khi dang loi
		return -1;
	}
	integral = 0; //Bat dau tu tich phan 0
	running = 1;
	silent_count = 0; //Dem lai tu dau
	lost_count = 0;
	fault_name = "SOFTWARE";
	if(hardware_mode){
		aegis_enable(AEGIS_CONTROL_PI_ENABLE); //Tu day duty do phan cung quyet dinh
	}
	return 0;
}

void control_stop(void){
	running = 0; //Ham ngat se dua duty ve 0
	aegis_disable(AEGIS_CONTROL_PI_ENABLE); //Neu khong tat, PI phan cung se tu chay lai sau khi xoa loi
	monitoring_stop_motor();
}

int control_set_hardware_mode(int enable){
	if(running){ //Chi doi khi dang dung
		return -1;
	}
	hardware_mode = enable;
	return 0;
}

int control_is_running(void){
	return running;
}

int control_set_setpoint(unsigned int value){
	if(value<CONTROL_SETPOINT_MINIMUM || value>CONTROL_SETPOINT_MAXIMUM){ //Ngoai khoang cho phep
		return -1;
	}
	setpoint = value;
	aegis_set_pi_setpoint(value); //PI phan cung dung chung diem dat
	return 0;
}

int control_set_gains(unsigned int proportional,unsigned int integral_value){
	if(proportional>CONTROL_GAIN_MAXIMUM || integral_value>CONTROL_GAIN_MAXIMUM){ //Qua lon
		return -1;
	}
	proportional_gain = proportional;
	integral_gain = integral_value;
	aegis_set_pi_gains(proportional,integral_value); //PI phan cung dung chung he so
	return 0;
}

unsigned int control_get_setpoint(void){
	return setpoint;
}

unsigned int control_get_measured(void){
	return measured;
}

unsigned int control_get_duty(void){
	return duty;
}

unsigned int control_get_milliseconds(void){
	return milliseconds;
}

const char *control_get_fault_name(void){
	return fault_name;
}

void control_advance_milliseconds(unsigned int duration){
	milliseconds = milliseconds + duration; //Goi luc dang tat ngat
}
