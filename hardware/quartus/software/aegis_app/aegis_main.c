#include "system.h" //SWITCH_BASE
#include "altera_avalon_pio_regs.h" //Doc cong tac
#include "aegis_driver.h" //Driver IP AEGIS
#include "aegis_control.h" //Vong dieu khien PI
#include "aegis_protocol.h" //Giao thuc serial voi ung dung PC
#include "aegis_board_test.h" //Chuong trinh thu board

#define BOARD_TEST_SWITCH 0x200 //SW9 bat luc khoi dong thi chay chuong trinh thu board
#define CONTROL_ENABLE_FLAGS (AEGIS_CONTROL_ADC_ENABLE|AEGIS_CONTROL_PWM_ENABLE|AEGIS_CONTROL_FAILSAFE_ENABLE) //Bat ADC, PWM, fail-safe

int main(){
	if(IORD_ALTERA_AVALON_PIO_DATA(SWITCH_BASE)&BOARD_TEST_SWITCH){ //Che do thu board
		board_test_run(); //Khong bao gio tra ve
	}
	aegis_initialize(); //Dua IP ve trang thai an toan
	aegis_enable(CONTROL_ENABLE_FLAGS); //Bat ADC, PWM, fail-safe
	control_initialize(); //Dang ky ngat va chay timer 1 ms
	protocol_initialize(); //Gui dong INFO, he thong o trang thai STOP cho lenh RUN
	while(1){
		protocol_poll(); //Nhan lenh, gui FAULT va TELEMETRY
	}
	return 0;
}
