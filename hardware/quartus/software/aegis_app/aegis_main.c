#include <unistd.h> //usleep
#include "system.h" //SWITCH_BASE
#include "sys/alt_stdio.h" //alt_putstr
#include "altera_avalon_pio_regs.h" //Doc cong tac
#include "aegis_driver.h" //Driver IP AEGIS
#include "aegis_control.h" //Vong dieu khien PI
#include "aegis_board_test.h" //Chuong trinh thu board va print_decimal

#define BOARD_TEST_SWITCH 0x200 //SW9 bat luc khoi dong thi chay chuong trinh thu board
#define CONTROL_ENABLE_FLAGS (AEGIS_CONTROL_ADC_ENABLE|AEGIS_CONTROL_PWM_ENABLE|AEGIS_CONTROL_FAILSAFE_ENABLE) //Bat ADC, PWM, fail-safe
#define STATUS_PERIOD_MICROSECONDS 200000 //In trang thai moi 200 ms

int main(){
	if(IORD_ALTERA_AVALON_PIO_DATA(SWITCH_BASE)&BOARD_TEST_SWITCH){ //Che do thu board
		board_test_run(); //Khong bao gio tra ve
	}
	alt_putstr("AEGIS control firmware\n"); //Bao firmware dieu khien da chay
	aegis_initialize(); //Dua IP ve trang thai an toan
	aegis_enable(CONTROL_ENABLE_FLAGS); //Bat ADC, PWM, fail-safe
	control_initialize(); //Dang ky ngat va chay timer 1 ms
	control_start(); //Bat vong dieu khien voi diem dat mac dinh
	while(1){
		usleep(STATUS_PERIOD_MICROSECONDS); //Cho 200 ms
		alt_putstr("time="); //In trang thai tam thoi, se thay bang TELEMETRY o #29
		print_decimal(control_get_milliseconds());
		alt_putstr(" setpoint=");
		print_decimal(control_get_setpoint());
		alt_putstr(" measured=");
		print_decimal(control_get_measured());
		alt_putstr(" duty=");
		print_decimal(control_get_duty());
		alt_putstr("\n");
	}
	return 0;
}
