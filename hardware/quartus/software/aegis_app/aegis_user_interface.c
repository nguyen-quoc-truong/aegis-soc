#include "system.h" //KEY_BASE, KEY_IRQ, HEX_LOW_BASE, HEX_HIGH_BASE, LED_BASE, SWITCH_BASE
#include "sys/alt_irq.h" //alt_ic_isr_register, alt_irq_disable_all
#include "altera_avalon_pio_regs.h" //Macro thanh ghi PIO
#include "aegis_driver.h" //Driver IP AEGIS
#include "aegis_control.h" //Vong dieu khien PI
#include "aegis_monitoring.h" //monitoring_motor_is_on
#include "aegis_user_interface.h" //Khai bao cua module nay

#define KEY_SETPOINT_UP 0x1 //KEY1: tang diem dat
#define KEY_SETPOINT_DOWN 0x2 //KEY2: giam diem dat
#define KEY_RUN_STOP_CLEAR 0x4 //KEY3: xoa loi, hoac chuyen RUN va STOP
#define KEY_MOTOR 0x8 //Nut MKE-M02: xoa loi, hoac bat tat dong co
#define KEY_ALL 0xF //Ca 4 nut
#define SWITCH_SHOW_SETPOINT 0x1 //SW0 bat thi HEX hien diem dat, tat thi hien gia tri do
#define LED_RUN 0x001 //LEDR0: dang RUN
#define LED_FAULT 0x002 //LEDR1: dang loi
#define LED_FAULT_HIGH 0x004 //LEDR2: vuot nguong tren
#define LED_FAULT_LOW 0x008 //LEDR3: duoi nguong duoi
#define LED_FAULT_SOFTWARE 0x010 //LEDR4: loi phan mem
#define LED_FAULT_CONTROL 0x020 //LEDR5: mat dieu khien
#define LED_FAULT_TONE 0x040 //LEDR6: nghe thay am bat thuong
#define LED_FAULT_CURRENT 0x080 //LEDR7: dong co qua dong
#define LED_SHOW_SETPOINT 0x200 //LEDR9: HEX dang hien diem dat
#define HEX_LOW_BLANK 0x0FFFFFFF //Tat HEX0 den HEX3
#define HEX_HIGH_BLANK 0x3FFF //Tat HEX4 va HEX5

static const unsigned char seven_segment_digits[10] = {0x40,0x79,0x24,0x30,0x19,0x12,0x02,0x78,0x00,0x10}; //Ma 7 doan cho so 0 den 9, doan sang khi bang 0
static volatile unsigned int pending_keys = 0; //Cac nut da nhan, cho vong lap chinh xu ly
static unsigned int last_refresh_time = 0; //Lan cap nhat HEX va LED gan nhat, ms

static void key_interrupt(void *context){ //Ham xu ly ngat nut nhan: chi ghi nhan roi thoat ngay
	unsigned int pressed = IORD_ALTERA_AVALON_PIO_EDGE_CAP(KEY_BASE); //Bit bang 1 la nut vua nhan
	IOWR_ALTERA_AVALON_PIO_EDGE_CAP(KEY_BASE,pressed); //Ghi 1 de xoa, dong thoi tat yeu cau ngat
	pending_keys = pending_keys|pressed; //Cong don, phong truong hop nhan nhieu nut truoc khi vong lap chinh kip xu ly
}

static void show_number(unsigned int value){ //Hien 4 chu so thap phan len HEX3 den HEX0
	unsigned int pattern = 0; //28 bit cho 4 chu so
	int position; //Vi tri chu so, 0 la HEX0
	for(position = 0; position<4; position++){
		pattern |= seven_segment_digits[value%10]<<(7*position); //Moi chu so chiem 7 bit
		value = value/10; //Sang chu so tiep theo
	}
	IOWR_ALTERA_AVALON_PIO_DATA(HEX_LOW_BASE,pattern); //Ghi ra HEX0 den HEX3
}

static void handle_keys(unsigned int keys){ //Thuc hien chuc nang cua cac nut da nhan
	unsigned int setpoint = control_get_setpoint(); //Diem dat hien tai
	if(keys&KEY_SETPOINT_UP){ //KEY1
		setpoint = setpoint + USER_INTERFACE_SETPOINT_STEP; //Tang 100 mV
		if(setpoint>CONTROL_SETPOINT_MAXIMUM){ //Kep ve 3000 mV
			setpoint = CONTROL_SETPOINT_MAXIMUM;
		}
		control_set_setpoint(setpoint);
	}
	if(keys&KEY_SETPOINT_DOWN){ //KEY2
		if(setpoint<CONTROL_SETPOINT_MINIMUM + USER_INTERFACE_SETPOINT_STEP){ //Kep ve 300 mV
			setpoint = CONTROL_SETPOINT_MINIMUM;
		}
		else{
			setpoint = setpoint - USER_INTERFACE_SETPOINT_STEP; //Giam 100 mV
		}
		control_set_setpoint(setpoint);
	}
	if(keys&KEY_RUN_STOP_CLEAR){ //KEY3
		if(aegis_is_fault()){ //Dang loi: xoa loi, ve STOP
			control_stop();
			aegis_clear_fault();
		}
		else if(control_is_running() || monitoring_motor_is_on()){ //Dang chay: dung ca vong dieu khien va dong co
			control_stop();
		}
		else{ //Dang dung: chay
			control_start();
		}
	}
	if(keys&KEY_MOTOR){ //Nut MKE-M02
		if(aegis_is_fault()){ //Dang loi: chi xoa loi, nhan them lan nua moi chay
			control_stop();
			aegis_clear_fault();
		}
		else{
			monitoring_toggle_motor();
		}
	}
}

static void refresh_outputs(void){ //Cap nhat HEX va LED theo trang thai hien tai
	unsigned int status = aegis_read_status(); //Co loi va nguon loi
	unsigned int leds = 0; //Gia tri ghi ra LEDR
	if(IORD_ALTERA_AVALON_PIO_DATA(SWITCH_BASE)&SWITCH_SHOW_SETPOINT){ //SW0 bat
		show_number(control_get_setpoint());
		leds |= LED_SHOW_SETPOINT;
	}
	else{
		show_number(control_get_measured());
	}
	if(control_is_running()){
		leds |= LED_RUN;
	}
	if(status&AEGIS_STATUS_FAULT){
		leds |= LED_FAULT;
	}
	if(status&AEGIS_STATUS_FAULT_HIGH){
		leds |= LED_FAULT_HIGH;
	}
	if(status&AEGIS_STATUS_FAULT_LOW){
		leds |= LED_FAULT_LOW;
	}
	if(status&AEGIS_STATUS_FAULT_SOFTWARE){
		leds |= LED_FAULT_SOFTWARE;
	}
	if(status&AEGIS_STATUS_FAULT_CONTROL){
		leds |= LED_FAULT_CONTROL;
	}
	if(status&AEGIS_STATUS_FAULT_TONE){
		leds |= LED_FAULT_TONE;
	}
	if(status&AEGIS_STATUS_FAULT_CURRENT){
		leds |= LED_FAULT_CURRENT;
	}
	IOWR_ALTERA_AVALON_PIO_DATA(LED_BASE,leds); //Ghi ra 10 LED
}

void user_interface_initialize(void){
	IOWR_ALTERA_AVALON_PIO_DATA(LED_BASE,0); //Tat het LED
	IOWR_ALTERA_AVALON_PIO_DATA(HEX_LOW_BASE,HEX_LOW_BLANK); //Tat HEX0 den HEX3
	IOWR_ALTERA_AVALON_PIO_DATA(HEX_HIGH_BASE,HEX_HIGH_BLANK); //Tat HEX4 va HEX5, khong dung
	IOWR_ALTERA_AVALON_PIO_EDGE_CAP(KEY_BASE,KEY_ALL); //Xoa cac lan nhan con sot tu luc reset
	alt_ic_isr_register(KEY_IRQ_INTERRUPT_CONTROLLER_ID,KEY_IRQ,key_interrupt,0,0); //Dang ky ham xu ly ngat IRQ 2
	IOWR_ALTERA_AVALON_PIO_IRQ_MASK(KEY_BASE,KEY_ALL); //Cho phep ca 3 nut tao ngat
}

void user_interface_poll(void){
	unsigned int keys; //Ban sao cua pending_keys
	alt_irq_context context; //Trang thai ngat truoc khi tat
	context = alt_irq_disable_all(); //Tat ngat: doc va xoa pending_keys khong bi ngat chen giua
	keys = pending_keys;
	pending_keys = 0;
	alt_irq_enable_all(context); //Bat lai ngat
	if(keys!=0){ //Co nut moi nhan
		handle_keys(keys);
		refresh_outputs(); //Cap nhat ngay de nguoi dung thay phan hoi
		last_refresh_time = control_get_milliseconds();
	}
	if(control_get_milliseconds() - last_refresh_time>=USER_INTERFACE_REFRESH_MILLISECONDS){ //Den luc cap nhat dinh ky
		last_refresh_time = control_get_milliseconds();
		refresh_outputs();
	}
}
