#include <unistd.h> //usleep
#include "system.h" //Dia chi va so ngat cua cac thiet bi, do BSP sinh ra
#include "io.h" //IORD, IOWR
#include "sys/alt_stdio.h" //alt_putstr, alt_putchar, alt_printf
#include "altera_avalon_pio_regs.h" //Macro doc ghi thanh ghi PIO
#include "aegis_data_acquisition_controller_registers.h" //Thanh ghi IP AEGIS

#define AEGIS_BASE DATA_ACQUISITION_CONTROLLER_BASE //Dia chi IP AEGIS
#define EXPECTED_SYSTEM_ID 0xAE015001 //ID dat trong Platform Designer
#define PWM_CHANNEL 0 //Kenh PWM dung de thu, ra chan GPIO[0]
#define PWM_PERIOD 1000 //1000 chu ky clock = 50 kHz
#define DUTY_STEP 50 //Moi buoc tang 5 phan tram
#define SAMPLE_DIVIDER 500 //Lay mau moi 10 us
#define AVERAGE_EXPONENT 4 //Trung binh 2^4 = 16 mau
#define GPIO_VOLTAGE_MILLIVOLTS 3300 //Muc cao cua chan GPIO
#define LOOP_DELAY_MICROSECONDS 100000 //100 ms moi vong, du cho mach loc RC on dinh
#define AVERAGE_TIMEOUT_LOOPS 100000 //So lan hoi toi da truoc khi bao loi ADC
#define AEGIS_RUN_FLAGS (AEGIS_CONTROL_ADC_ENABLE|AEGIS_CONTROL_PWM_ENABLE|AEGIS_CONTROL_FAILSAFE_ENABLE) //Bat ADC, PWM, fail-safe
#define KEY_PRINT_STATUS 0x1 //KEY1 la bit 0 cua PIO key
#define KEY_SOFTWARE_FAULT 0x2 //KEY2 la bit 1
#define KEY_FAULT_CLEAR 0x4 //KEY3 la bit 2
#define KEY_ALL 0x7 //Ca 3 nut
#define HEX_BLANK 0x7F //Tat het 7 doan

static const unsigned char seven_segment_digits[10] = {0x40,0x79,0x24,0x30,0x19,0x12,0x02,0x78,0x00,0x10}; //Ma 7 doan cho so 0 den 9, doan sang khi bang 0

void print_decimal(unsigned int value){ //In so thap phan, vi alt_printf chi ho tro %x khong ho tro %d
	char digits[10]; //So 32 bit co toi da 10 chu so
	int count = 0; //So chu so da tach ra
	do{
		digits[count] = '0' + value%10; //Lay chu so hang don vi
		value = value/10; //Bo chu so hang don vi
		count = count + 1; //Dem them 1 chu so
	}while(value>0);
	while(count>0){ //In nguoc lai, tu chu so hang cao nhat
		count = count - 1; //Lui ve chu so truoc
		alt_putchar(digits[count]); //In 1 ky tu
	}
}

void show_on_hex(unsigned int value){ //Hien 4 chu so thap phan len HEX3 den HEX0
	unsigned int pattern = 0; //28 bit cho 4 chu so
	int position; //Vi tri chu so, 0 la HEX0
	for(position = 0; position<4; position++){
		pattern |= seven_segment_digits[value%10]<<(7*position); //Moi chu so chiem 7 bit
		value = value/10; //Sang chu so tiep theo
	}
	IOWR_ALTERA_AVALON_PIO_DATA(HEX_LOW_BASE,pattern); //Ghi ra HEX0 den HEX3
	IOWR_ALTERA_AVALON_PIO_DATA(HEX_HIGH_BASE,(HEX_BLANK<<7)|HEX_BLANK); //Tat HEX4 va HEX5
}

void aegis_initialize(void){ //Cau hinh IP AEGIS cho chuong trinh thu
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_CONTROL,0); //Tat het truoc khi cau hinh
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_SAMPLE_DIVIDER,SAMPLE_DIVIDER); //Chu ky lay mau
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_ADC_CONFIG,AEGIS_ADC_CONFIG_VALUE(0,AVERAGE_EXPONENT)); //Kenh 0, trung binh 16 mau
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_PWM_PERIOD(PWM_CHANNEL),PWM_PERIOD); //Chu ky PWM
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_PWM_DUTY(PWM_CHANNEL),0); //Bat dau tu duty 0
	AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_CONTROL,AEGIS_RUN_FLAGS); //Bat ADC, PWM, fail-safe
}

int wait_new_average(void){ //Cho gia tri trung binh moi roi doc ra, tra ve -1 neu ADC khong chay
	int loop; //Dem so lan hoi
	for(loop = 0; loop<AVERAGE_TIMEOUT_LOOPS; loop++){
		if(AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_STATUS)&AEGIS_STATUS_NEW_AVERAGE){ //Co gia tri moi
			return AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_ADC_AVERAGE); //Doc ra cung xoa co NEW_AVERAGE
		}
	}
	return -1; //Het thoi gian cho
}

void handle_keys(void){ //Xu ly nut nhan bang cach hoi thanh ghi bat canh cua PIO key
	unsigned int pressed = IORD_ALTERA_AVALON_PIO_EDGE_CAP(KEY_BASE); //Bit bang 1 la nut da duoc nhan
	if(pressed&KEY_PRINT_STATUS){ //KEY1: in trang thai
		alt_printf("KEY1: STATUS=0x%x FIFO_COUNT=",AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_STATUS)); //In thanh ghi STATUS dang hex
		print_decimal(AEGIS_READ(AEGIS_BASE,AEGIS_REGISTER_FIFO_COUNT)); //In so phan tu trong FIFO
		alt_putstr("\n"); //Xuong dong
	}
	if(pressed&KEY_SOFTWARE_FAULT){ //KEY2: tao loi phan mem
		AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_CONTROL,AEGIS_RUN_FLAGS|AEGIS_CONTROL_SOFTWARE_FAULT); //PWM phai bi cat
		alt_putstr("KEY2: software fault, PWM must be off\n"); //Bao da tao loi
	}
	if(pressed&KEY_FAULT_CLEAR){ //KEY3: xoa loi
		AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_CONTROL,AEGIS_RUN_FLAGS|AEGIS_CONTROL_FAULT_CLEAR); //PWM chay lai
		alt_putstr("KEY3: fault cleared\n"); //Bao da xoa loi
	}
	IOWR_ALTERA_AVALON_PIO_EDGE_CAP(KEY_BASE,pressed); //Ghi 1 vao cac bit da xu ly de xoa
}

int main(){
	unsigned int system_id = IORD(SYSTEM_ID_BASE,0); //Doc ID phan cung
	unsigned int duty = 0; //Do rong xung hien tai, tu 0 den PWM_PERIOD
	unsigned int expected; //Dien ap trung binh ly thuyet, mV
	int average; //Dien ap do duoc, mV, -1 neu ADC khong chay
	alt_putstr("AEGIS board test\n"); //Bao chuong trinh da chay
	alt_printf("System ID: 0x%x\n",system_id); //In ID phan cung
	if(system_id!=EXPECTED_SYSTEM_ID){ //Sai phan cung
		alt_putstr("ERROR: wrong hardware, program the latest .sof\n"); //Nhac nap lai file .sof moi
	}
	aegis_initialize(); //Cau hinh IP AEGIS
	IOWR_ALTERA_AVALON_PIO_EDGE_CAP(KEY_BASE,KEY_ALL); //Xoa cac lan nhan con sot lai tu luc reset
	while(1){
		AEGIS_WRITE(AEGIS_BASE,AEGIS_REGISTER_PWM_DUTY(PWM_CHANNEL),duty); //Dat do rong xung moi
		usleep(LOOP_DELAY_MICROSECONDS); //Cho mach loc RC on dinh
		average = wait_new_average(); //Doc dien ap trung binh
		expected = duty*GPIO_VOLTAGE_MILLIVOLTS/PWM_PERIOD; //Duty nhan 3300 mV
		alt_putstr("duty="); //Bat dau dong ket qua
		print_decimal(duty*100/PWM_PERIOD); //Duty theo phan tram
		if(average<0){ //ADC khong tra ket qua
			alt_putstr("% ERROR: no new average, check ADC pins\n"); //Bao loi ADC
		}
		else{
			alt_putstr("% measured="); //Gia tri do
			print_decimal(average); //In mV do duoc
			alt_putstr(" mV expected="); //Gia tri ly thuyet
			print_decimal(expected); //In mV ly thuyet
			alt_putstr(" mV\n"); //Xuong dong
			show_on_hex(average); //Hien gia tri do len HEX
		}
		IOWR_ALTERA_AVALON_PIO_DATA(LED_BASE,IORD_ALTERA_AVALON_PIO_DATA(SWITCH_BASE)); //LED chay theo cong tac
		handle_keys(); //Xu ly nut nhan
		duty = duty + DUTY_STEP; //Buoc tiep theo
		if(duty>PWM_PERIOD){ //Qua 100 phan tram thi quay lai 0
			duty = 0; //Bat dau lai
		}
	}
	return 0;
}
