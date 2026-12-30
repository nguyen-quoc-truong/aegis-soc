#include "aegis_fault.h" //Ngat loi va nguong mac dinh
#include "system.h" //SWITCH_BASE
#include "altera_avalon_pio_regs.h" //Doc cong tac
#include "aegis_driver.h" //Driver IP AEGIS
#include "aegis_control.h" //Vong dieu khien PI
#include "aegis_protocol.h" //Giao thuc serial voi ung dung PC
#include "aegis_oled.h" //Man hinh OLED
#include "aegis_user_interface.h" //Nut nhan, HEX, LED
#include "aegis_board_test.h" //Chuong trinh thu board
#include "aegis_monitoring.h" //Dong co, micro, dong dien

#define BOARD_TEST_SWITCH 0x200 //SW9 bat luc khoi dong thi chay chuong trinh thu board
#define CONTROL_ENABLE_FLAGS (AEGIS_CONTROL_ADC_ENABLE|AEGIS_CONTROL_PWM_ENABLE|AEGIS_CONTROL_FAILSAFE_ENABLE) //Bat ADC, PWM, fail-safe
#define DISPLAY_PERIOD_MILLISECONDS 200 //Cap nhat man hinh 5 lan moi giay
#define DISPLAY_VALUE_COLUMN 10 //Cot bat dau cua cac gia tri

static void display_labels(void){ //Ve cac nhan co dinh, chi ve 1 lan
	oled_print(0,0,"AEGIS     CHANNEL 0"); //Tieu de
	oled_print(2,0,"STATE"); //Trang thai
	oled_print(3,0,"SETPOINT"); //Diem dat
	oled_print(3,15,"MV"); //Don vi
	oled_print(4,0,"MEASURED"); //Gia tri do
	oled_print(4,15,"MV");
	oled_print(5,0,"DUTY"); //Do rong xung
	oled_print(5,13,"."); //Dau thap phan
	oled_print(5,15,"%");
	oled_print(6,0,"FAULT"); //Nguon loi
	oled_print(7,0,"REACTION"); //Thoi gian phan ung cua CPU khi loi
	oled_print(7,16,"NS");
}

static void display_update(void){ //Cap nhat cac gia tri thay doi
	unsigned int duty = control_get_duty(); //Phan nghin
	unsigned int source = aegis_read_status()&AEGIS_FAULT_SOURCE_MASK; //Nguon loi
	if(aegis_is_fault()){ //Chuoi co dau cach phia sau de xoa chu cu dai hon
		oled_print(2,DISPLAY_VALUE_COLUMN,"FAULT");
	}
	else if(control_is_running()){
		oled_print(2,DISPLAY_VALUE_COLUMN,"RUN  ");
	}
	else{
		oled_print(2,DISPLAY_VALUE_COLUMN,"STOP ");
	}
	oled_print_number(3,DISPLAY_VALUE_COLUMN,control_get_setpoint(),4); //Diem dat, 4 chu so
	oled_print_number(4,DISPLAY_VALUE_COLUMN,control_get_measured(),4); //Gia tri do, 4 chu so
	oled_print_number(5,DISPLAY_VALUE_COLUMN,duty/10,3); //Phan nguyen cua phan tram
	oled_print_number(5,14,duty%10,1); //Phan thap phan
	if(source&AEGIS_STATUS_FAULT_HIGH){
		oled_print(6,DISPLAY_VALUE_COLUMN,"HIGH    ");
	}
	else if(source&AEGIS_STATUS_FAULT_LOW){
		oled_print(6,DISPLAY_VALUE_COLUMN,"LOW     ");
	}
	else if(source&AEGIS_STATUS_FAULT_SOFTWARE){
		oled_print(6,DISPLAY_VALUE_COLUMN,"        "); //Xoa ten cu dai hon
		oled_print(6,DISPLAY_VALUE_COLUMN,control_get_fault_name());
	}
	else if(source&AEGIS_STATUS_FAULT_CONTROL){
		oled_print(6,DISPLAY_VALUE_COLUMN,"CONTROL ");
	}
	else if(source&AEGIS_STATUS_FAULT_TONE){
		oled_print(6,DISPLAY_VALUE_COLUMN,"        "); //Xoa ten cu dai hon
		oled_print(6,DISPLAY_VALUE_COLUMN,monitoring_get_sound_name()); //TONE hoac CLAP
	}
	else if(source&AEGIS_STATUS_FAULT_CURRENT){
		oled_print(6,DISPLAY_VALUE_COLUMN,"CURRENT ");
	}
	else{
		oled_print(6,DISPLAY_VALUE_COLUMN,"NONE    ");
	}
	oled_print_number(7,DISPLAY_VALUE_COLUMN,fault_get_reaction_nanoseconds(),5); //0 khi chua co loi nao
}

int main(){
	int display_present; //1 neu tim thay man hinh OLED
	unsigned int last_display_time = 0; //Lan cap nhat man hinh gan nhat, ms
	if(IORD_ALTERA_AVALON_PIO_DATA(SWITCH_BASE)&BOARD_TEST_SWITCH){ //Che do thu board
		board_test_run(); //Khong bao gio tra ve
	}
	aegis_initialize(); //Dua IP ve trang thai an toan
	aegis_enable(CONTROL_ENABLE_FLAGS); //Bat ADC, PWM, fail-safe
	control_initialize(); //Dang ky ngat va chay timer 1 ms
	fault_initialize(); //Nguong an toan mac dinh va ngat loi IRQ 0
	monitoring_initialize(); //Dong co dung, cac tinh nang moi deu tat
	protocol_initialize(); //Gui dong INFO, he thong o trang thai STOP cho lenh RUN
	user_interface_initialize(); //Tat HEX, LED va bat ngat nut nhan
	display_present = (oled_initialize()==0); //Khong co man hinh thi firmware van chay
	if(display_present){
		display_labels();
	}
	while(1){
		protocol_poll(); //Nhan lenh, gui FAULT va TELEMETRY
		user_interface_poll(); //Xu ly nut nhan, cap nhat HEX va LED
		if(display_present && control_get_milliseconds() - last_display_time>=DISPLAY_PERIOD_MILLISECONDS){ //Den luc cap nhat man hinh
			last_display_time = control_get_milliseconds();
			display_update();
		}
	}
	return 0;
}
