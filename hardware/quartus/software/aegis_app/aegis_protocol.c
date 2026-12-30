#include <string.h> //strcmp
#include "system.h" //JTAG_UART_BASE, SYSTEM_ID_BASE
#include "io.h" //IORD
#include "sys/alt_stdio.h" //alt_putstr, alt_putchar
#include "altera_avalon_jtag_uart_regs.h" //Macro thanh ghi JTAG UART
#include "aegis_driver.h" //Driver IP AEGIS
#include "aegis_control.h" //Vong dieu khien PI
#include "aegis_board_test.h" //print_decimal
#include "aegis_recorder.h" //Ghi mau tho bang DMA
#include "aegis_benchmark.h" //So sanh CPU, FIFO va DMA
#include "aegis_stream.h" //Hai vung nho luan phien
#include "aegis_reaction.h" //Do thoi gian phan ung nhieu lan
#include "aegis_monitoring.h" //Dong co, micro, dong dien
#include "aegis_history.h" //Ghi dai vao SDRAM
#include "aegis_spectrum.h" //Pho tan so bang phan cung
#include "aegis_protocol.h" //Khai bao cua module nay

#define PROTOCOL_FIELD_COUNT 4 //Ten lenh va toi da 3 tham so
#define PROTOCOL_RAW_SAMPLES_PER_LINE 16 //So mau tren 1 dong RAW
#define PROTOCOL_STREAM_SECONDS_MAXIMUM 60 //Thoi gian ghi lien tuc dai nhat
#define PROTOCOL_NUMBER_DIGITS 7 //So chu so toi da cua 1 tham so
#define PROTOCOL_CAPTURE_TIMEOUT_MILLISECONDS 200 //Thoi gian cho FIFO day toi da
#define PROTOCOL_CAPTURE_PERIOD_NANOSECONDS (AEGIS_DEFAULT_SAMPLE_DIVIDER*(1<<AEGIS_DEFAULT_AVERAGE_EXPONENT)*AEGIS_NANOSECONDS_PER_CYCLE) //Moi gia tri trung binh cach nhau 500 x 16 x 20 ns = 160 us

static char line[PROTOCOL_LINE_LENGTH]; //Bo dem dong dang nhan
static int line_length = 0; //So ky tu da nhan trong dong
static int line_too_long = 0; //1 khi dong vuot qua bo dem, bo qua den het dong
static unsigned int telemetry_rate = PROTOCOL_DEFAULT_RATE; //So dong TELEMETRY moi giay
static unsigned int last_telemetry_time = 0; //Thoi diem gui TELEMETRY gan nhat, ms
static int fault_reported = 0; //1 khi da gui dong FAULT cho loi hien tai
static unsigned int unread_data = 0; //Ky tu nhan duoc trong luc STREAM, cho protocol_poll xu ly
static int monitor_pending = 0; //1 khi con no 1 dong MONITOR sau dong TELEMETRY

static void print_hexadecimal(unsigned int value){ //In 8 chu so hex viet hoa, alt_printf chi in chu thuong
	int shift; //Vi tri 4 bit dang in
	for(shift = 28; shift>=0; shift = shift - 4){
		alt_putchar("0123456789ABCDEF"[(value>>shift)&0xF]); //Lay 4 bit, doi sang ky tu hex
	}
}

static void print_sample(unsigned int value){ //In 1 mau 12 bit bang 3 chu so hex, nhanh hon so thap phan vi khong can phep chia
	int shift; //Vi tri 4 bit dang in
	for(shift = 8; shift>=0; shift = shift - 4){
		alt_putchar("0123456789ABCDEF"[(value>>shift)&0xF]); //Lay 4 bit, doi sang ky tu hex
	}
}

static const char *fault_source_name(unsigned int source){ //Doi bit nguon loi thanh chu theo giao thuc
	if(source&AEGIS_STATUS_FAULT_HIGH){
		return "HIGH";
	}
	if(source&AEGIS_STATUS_FAULT_LOW){
		return "LOW";
	}
	if(source&AEGIS_STATUS_FAULT_SOFTWARE){
		return control_get_fault_name(); //CONTROL, ADC hoac SOFTWARE
	}
	if(source&AEGIS_STATUS_FAULT_CONTROL){ //Dut day hoac mat dieu khien
		return "CONTROL";
	}
	if(source&AEGIS_STATUS_FAULT_TONE){ //Micro nghe thay am can tim
		return monitoring_get_sound_name(); //TONE hoac CLAP
	}
	if(source&AEGIS_STATUS_FAULT_CURRENT){ //Dong co qua dong
		return "CURRENT";
	}
	return "NONE";
}

static const char *state_name(void){ //Trang thai he thong theo giao thuc
	if(aegis_is_fault()){
		return "FAULT";
	}
	if(control_is_running()){
		return "RUN";
	}
	return "STOP";
}

static int output_has_space(void){ //Tra ve 1 neu bo dem ghi cua JTAG UART con du cho 1 dong, tranh treo khi khong co terminal doc
	unsigned int control = IORD_ALTERA_AVALON_JTAG_UART_CONTROL(JTAG_UART_BASE); //Thanh ghi CONTROL, bit 31:16 la WSPACE
	unsigned int space = (control&ALTERA_AVALON_JTAG_UART_CONTROL_WSPACE_MSK)>>ALTERA_AVALON_JTAG_UART_CONTROL_WSPACE_OFST; //So byte con trong
	return space>=PROTOCOL_LINE_LENGTH;
}

static void send_ok(const char *command){ //Gui OK,<lenh>
	alt_putstr("OK,");
	alt_putstr(command);
	alt_putchar('\n');
}

static void send_error(const char *code,const char *command){ //Gui ERROR,<ma loi>,<lenh>
	alt_putstr("ERROR,");
	alt_putstr(code);
	alt_putchar(',');
	alt_putstr(command);
	alt_putchar('\n');
}

static void send_telemetry(void){ //Gui TELEMETRY,<time>,<setpoint>,<measured>,<duty>,<state>,<fault_source>
	alt_putstr("TELEMETRY,");
	print_decimal(control_get_milliseconds()); //Thoi gian, ms
	alt_putchar(',');
	print_decimal(control_get_setpoint()); //Diem dat, mV
	alt_putchar(',');
	print_decimal(control_get_measured()); //Gia tri do, mV
	alt_putchar(',');
	print_decimal(control_get_duty()); //Duty, phan nghin
	alt_putchar(',');
	alt_putstr(state_name()); //STOP, RUN hoac FAULT
	alt_putchar(',');
	alt_putstr(fault_source_name(aegis_read_status()&AEGIS_FAULT_SOURCE_MASK)); //Nguon loi
	alt_putchar('\n');
}

static void send_monitor(void){ //Gui MONITOR,<time>,<motor_duty>,<current>,<tone_level>
	alt_putstr("MONITOR,");
	print_decimal(control_get_milliseconds()); //Thoi gian, ms
	alt_putchar(',');
	print_decimal(monitoring_get_motor_duty()); //Duty dong co, phan nghin
	alt_putchar(',');
	print_decimal(monitoring_get_current()); //Dong dien dong co, mA
	alt_putchar(',');
	print_decimal(monitoring_get_tone_level()); //Bien do am can tim, mV
	alt_putchar('\n');
}

static void send_fault(void){ //Gui FAULT,<time>,<source>,<value>
	aegis_fault_log log; //Thong tin loi do IP chot lai
	unsigned int elapsed_cycles; //So chu ky clock tu luc loi den bay gio
	aegis_read_fault_log(&log);
	elapsed_cycles = aegis_read_timestamp() - log.time; //Phep tru khong dau van dung khi bo dem tran
	alt_putstr("FAULT,");
	print_decimal(control_get_milliseconds() - elapsed_cycles/AEGIS_CLOCK_CYCLES_PER_MILLISECOND); //Doi ve cung moc thoi gian voi TELEMETRY
	alt_putchar(',');
	alt_putstr(fault_source_name(log.source)); //Nguon loi
	alt_putchar(',');
	print_decimal(log.value); //Gia tri luc loi, mV
	alt_putchar('\n');
}

static int parse_number(const char *text,unsigned int *value){ //Doi chuoi so thap phan thanh so, tra ve -1 neu sai
	unsigned int result = 0; //Gia tri dang tinh
	int count = 0; //So chu so da doc
	while(text[count]!='\0'){
		if(text[count]<'0' || text[count]>'9'){ //Khong phai chu so
			return -1;
		}
		if(count>=PROTOCOL_NUMBER_DIGITS){ //Qua nhieu chu so
			return -1;
		}
		result = result*10 + (text[count] - '0'); //Them 1 chu so vao ben phai
		count = count + 1;
	}
	if(count==0){ //Truong rong
		return -1;
	}
	*value = result;
	return 0;
}

static void run_capture(unsigned int new_setpoint){ //Doi diem dat va gui 256 gia tri trung binh dau tien sau buoc, lay tu FIFO
	unsigned int old_setpoint = control_get_setpoint(); //Diem dat truoc buoc
	unsigned int start; //Thoi diem bat dau, ms
	unsigned int count; //So phan tu bat duoc
	unsigned int index; //Bien chay
	while(aegis_fifo_count()>0){ //Lay het phan tu cu, FIFO bat dau ghi tu luc nay
		aegis_read_fifo(0);
	}
	control_set_setpoint(new_setpoint); //Ngat timer ke tiep (toi da 1 ms) se dieu khien theo diem dat moi
	start = control_get_milliseconds();
	while(aegis_fifo_count()<AEGIS_FIFO_DEPTH && control_get_milliseconds() - start<PROTOCOL_CAPTURE_TIMEOUT_MILLISECONDS){ //Cho FIFO day hoac het thoi gian
	}
	count = aegis_fifo_count(); //Thuong la 256
	alt_putstr("CAPTURE,");
	print_decimal(start); //Thoi diem buoc, ms
	alt_putchar(',');
	print_decimal(old_setpoint); //Diem dat cu, mV
	alt_putchar(',');
	print_decimal(new_setpoint); //Diem dat moi, mV
	alt_putchar(',');
	print_decimal(monitoring_get_average_period()); //Khoang cach giua 2 mau, ns
	alt_putchar(',');
	print_decimal(count); //So mau se gui
	alt_putchar('\n');
	for(index = 0; index<count; index++){ //Gui tung mau, cu nhat truoc
		alt_putstr("SAMPLE,");
		print_decimal(index);
		alt_putchar(',');
		print_decimal(aegis_read_fifo(0)); //Moi lan doc lay ra 1 phan tu
		alt_putchar('\n');
	}
	alt_putstr("CAPTURE_END\n");
}

static void run_record(unsigned int channel){ //Ghi 8000 mau tho cua 1 kenh bang DMA roi gui len may tinh
	unsigned int start = control_get_milliseconds(); //Thoi diem bat dau, ms
	unsigned int index; //Bien chay
	if(recorder_capture(channel)!=0){ //DMA khong bao xong
		send_error("TIMEOUT","RECORD");
		return;
	}
	alt_putstr("RECORD,");
	print_decimal(start); //Thoi diem bat dau, ms
	alt_putchar(',');
	print_decimal(channel); //Kenh ADC
	alt_putchar(',');
	print_decimal(RECORDER_PERIOD_NANOSECONDS); //Khoang cach giua 2 mau, ns
	alt_putchar(',');
	print_decimal(RECORDER_SAMPLE_COUNT); //So mau se gui
	alt_putchar(',');
	print_decimal(recorder_get_lost_count()); //So mau DMA lam mat trong lan ghi nay
	alt_putchar('\n');
	for(index = 0; index<RECORDER_SAMPLE_COUNT; index++){
		if(index%PROTOCOL_RAW_SAMPLES_PER_LINE==0){ //Dau dong moi
			alt_putstr("RAW,");
			print_decimal(index); //So thu tu cua mau dau tien trong dong
			alt_putchar(',');
		}
		print_sample(recorder_get_sample(index));
		if(index%PROTOCOL_RAW_SAMPLES_PER_LINE==PROTOCOL_RAW_SAMPLES_PER_LINE - 1){ //Het dong
			alt_putchar('\n');
		}
	}
	alt_putstr("RECORD_END\n");
}
static void send_benchmark(unsigned int divider){ //Do 3 cach lay mau, moi cach tra ve 1 dong BENCHMARK
	static const char *const method_names[BENCHMARK_METHOD_COUNT] = {"CPU","FIFO","DMA"}; //Thu tu giong aegis_benchmark.h
	benchmark_result results[BENCHMARK_METHOD_COUNT]; //Do xong het roi moi in, de viec in khong lam CPU ban
	unsigned int index; //Bien chay
	benchmark_run(divider,results);
	for(index = 0; index<BENCHMARK_METHOD_COUNT; index++){
		alt_putstr("BENCHMARK,");
		alt_putstr(method_names[index]); //Cach lay mau
		alt_putchar(',');
		print_decimal(divider); //Chu ky lay mau, chu ky clock
		alt_putchar(',');
		print_decimal(results[index].expected_count); //So mau ADC da do
		alt_putchar(',');
		print_decimal(results[index].received_count); //So mau vao toi bo nho
		alt_putchar(',');
		print_decimal(results[index].load); //Tai CPU, phan nghin
		alt_putchar(',');
		print_decimal(results[index].missed_control_count); //So nhip dieu khien bi lo
		alt_putchar('\n');
	}
}
static void run_stream(unsigned int channel,unsigned int seconds){ //Ghi lien tuc bang 2 vung nho luan phien, dung khi het gio hoac co lenh moi
	unsigned int start = control_get_milliseconds(); //Thoi diem bat dau, ms
	unsigned int block_count = 0; //So nua vung nho da xu ly
	stream_block block; //Ket qua cua nua vua xu ly
	alt_putstr("STREAM,");
	print_decimal(start);
	alt_putchar(',');
	print_decimal(channel); //Kenh ADC
	alt_putchar(',');
	print_decimal(STREAM_PERIOD_NANOSECONDS); //Khoang cach giua 2 mau, ns
	alt_putchar(',');
	print_decimal(STREAM_BLOCK_SAMPLES); //So mau trong 1 nua
	alt_putchar('\n');
	stream_start(channel);
	while(control_get_milliseconds() - start<seconds*1000 && (unread_data&ALTERA_AVALON_JTAG_UART_DATA_RVALID_MSK)==0){
		unread_data = IORD_ALTERA_AVALON_JTAG_UART_DATA(JTAG_UART_BASE); //Co ky tu moi thi dung de xu ly lenh do
		if(stream_block_is_ready()){
			stream_process_block(&block); //DMA van dang ghi nua kia
			alt_putstr("BLOCK,");
			print_decimal(block_count);
			alt_putchar(',');
			print_decimal(block.minimum); //mV
			alt_putchar(',');
			print_decimal(block.maximum); //mV
			alt_putchar(',');
			print_decimal(block.mean); //mV
			alt_putchar(',');
			print_decimal(block.crossing_count); //De ung dung tinh tan so
			alt_putchar(',');
			print_decimal(block.crossing_position);
			alt_putchar(',');
			print_decimal(block.busy_cycles/(AEGIS_CLOCK_CYCLES_PER_MILLISECOND/1000)); //Thoi gian CPU xu ly, us
			alt_putchar('\n');
			block_count = block_count + 1;
		}
	}
	alt_putstr("STREAM_END,");
	print_decimal(block_count); //So nua da xu ly
	alt_putchar(',');
	print_decimal(stream_get_overrun_count()); //So lan bi ghi de
	alt_putchar(',');
	print_decimal(stream_get_lost_count()); //So mau DMA lam mat
	alt_putchar('\n');
	stream_stop();
}
static void run_reaction(unsigned int count){ //Tao loi nhieu lan va gui thoi gian phan ung cua tung lan
	unsigned int start = control_get_milliseconds(); //Thoi diem bat dau, ms
	unsigned int index; //Bien chay
	const char *state = state_name(); //RUN hoac STOP, luc dang RUN thi vong dieu khien lam cham CPU
	if(reaction_measure(count)!=0){ //Mach so sanh nguong khong bao loi
		send_error("TIMEOUT","REACTION");
		return;
	}
	alt_putstr("REACTION,");
	print_decimal(start);
	alt_putchar(',');
	alt_putstr(state); //Trang thai luc do
	alt_putchar(',');
	print_decimal(count); //So lan do
	alt_putchar('\n');
	for(index = 0; index<count; index++){ //Do xong het moi in, de viec in khong anh huong ket qua
		alt_putstr("TIME,");
		print_decimal(index);
		alt_putchar(',');
		print_decimal(reaction_get_nanoseconds(index)); //ns
		alt_putchar('\n');
	}
	alt_putstr("REACTION_END\n");
}
static void send_history_end(void){ //Gui HISTORY_END,<duration>,<fault_offset>,<lost>
	history_summary summary; //Tong ket cua lan ghi vua dung
	history_get_summary(&summary);
	alt_putstr("HISTORY_END,");
	print_decimal(summary.duration); //Do dai doan giu duoc, ms
	alt_putchar(',');
	print_decimal(summary.fault_offset); //Loi truoc diem cuoi bao nhieu ms, 0 la khong co loi
	alt_putchar(',');
	print_decimal(summary.lost_count); //So mau DMA lam mat
	alt_putchar('\n');
}

static void run_replay(unsigned int channel,unsigned int milliseconds,unsigned int step){ //Gui lai 1 doan trong SDRAM, cung dinh dang voi RECORD
	history_summary summary; //De lay so mau mat
	int count = history_select(channel,milliseconds,step); //So mau se gui
	int index; //Bien chay
	if(count<0){ //Khong con du lieu xa toi do
		send_error("OUT_OF_RANGE","REPLAY");
		return;
	}
	history_get_summary(&summary);
	alt_putstr("RECORD,");
	print_decimal(control_get_milliseconds()); //Thoi diem gui, ms
	alt_putchar(',');
	print_decimal(channel); //Kenh ADC
	alt_putchar(',');
	print_decimal(history_get_period()); //Khoang cach giua 2 mau, ns
	alt_putchar(',');
	print_decimal(count); //So mau se gui
	alt_putchar(',');
	print_decimal(summary.lost_count); //So mau DMA lam mat
	alt_putchar('\n');
	for(index = 0; index<count; index++){
		if(index%PROTOCOL_RAW_SAMPLES_PER_LINE==0){ //Dau dong moi
			alt_putstr("RAW,");
			print_decimal(index); //So thu tu cua mau dau tien trong dong
			alt_putchar(',');
		}
		print_sample(history_get_sample());
		if(index%PROTOCOL_RAW_SAMPLES_PER_LINE==PROTOCOL_RAW_SAMPLES_PER_LINE - 1){ //Het dong
			alt_putchar('\n');
		}
	}
	alt_putstr("RECORD_END\n");
}

static void run_memory_test(void){ //Gui MEMORY,<kilobytes>,<tested_words>,<errors>
	unsigned int tested_count; //So tu da thu
	unsigned int errors = history_test_memory(&tested_count); //So tu doc sai
	alt_putstr("MEMORY,");
	print_decimal(SDRAM_SPAN/1024); //Dung luong, KB
	alt_putchar(',');
	print_decimal(tested_count);
	alt_putchar(',');
	print_decimal(errors);
	alt_putchar('\n');
}
static void print_amplitude(unsigned int value){ //In bien do 16 bit bang 4 chu so hex
	int shift; //Vi tri 4 bit dang in
	for(shift = 12; shift>=0; shift = shift - 4){
		alt_putchar("0123456789ABCDEF"[(value>>shift)&0xF]); //Lay 4 bit, doi sang ky tu hex
	}
}

static void run_spectrum(unsigned int channel,unsigned int compare){ //Do 1 kenh, tinh pho bang phan cung, gui 512 bien do
	unsigned int start = control_get_milliseconds(); //Thoi diem bat dau, ms
	unsigned int index; //Bien chay
	if(spectrum_measure(channel)!=0){ //DMA hoac mach FFT khong bao xong
		send_error("TIMEOUT","SPECTRUM");
		return;
	}
	if(compare){
		spectrum_run_software(); //CPU tinh lai cung bo mau
	}
	alt_putstr("SPECTRUM,");
	print_decimal(start); //Thoi diem bat dau, ms
	alt_putchar(',');
	print_decimal(channel); //Kenh ADC
	alt_putchar(',');
	print_decimal(SPECTRUM_BIN_MILLIHERTZ); //Khoang cach giua 2 tan so, mHz
	alt_putchar(',');
	print_decimal(SPECTRUM_BIN_COUNT); //So bien do se gui
	alt_putchar(',');
	print_decimal(spectrum_get_hardware_cycles()*AEGIS_NANOSECONDS_PER_CYCLE); //Thoi gian mach FFT tinh, ns
	alt_putchar(',');
	print_decimal(spectrum_get_total_cycles()*AEGIS_NANOSECONDS_PER_CYCLE); //Ke ca CPU chep du lieu, ns
	alt_putchar(',');
	print_decimal(spectrum_get_software_cycles()*AEGIS_NANOSECONDS_PER_CYCLE); //Thoi gian CPU tinh, ns, 0 neu khong so sanh
	alt_putchar(',');
	print_decimal(spectrum_get_largest_difference()); //Chenh lech lon nhat giua 2 cach, mV
	alt_putchar('\n');
	for(index = 0; index<SPECTRUM_BIN_COUNT; index++){
		if(index%PROTOCOL_RAW_SAMPLES_PER_LINE==0){ //Dau dong moi
			alt_putstr("BIN,");
			print_decimal(index); //So thu tu cua tan so dau tien trong dong
			alt_putchar(',');
		}
		print_amplitude(spectrum_get_amplitude(index)); //mV nhan 16
		if(index%PROTOCOL_RAW_SAMPLES_PER_LINE==PROTOCOL_RAW_SAMPLES_PER_LINE - 1){ //Het dong
			alt_putchar('\n');
		}
	}
	alt_putstr("SPECTRUM_END\n");
}

static void execute_line(void){ //Tach cac truong trong bo dem line va thuc hien lenh
	char *fields[PROTOCOL_FIELD_COUNT]; //Con tro toi dau moi truong
	unsigned int numbers[PROTOCOL_FIELD_COUNT]; //Gia tri so cua cac tham so, numbers[1] la tham so dau tien
	int field_count = 1; //So truong, truong 0 la ten lenh
	int index; //Bien chay
	fields[0] = line;
	for(index = 0; line[index]!='\0'; index++){ //Thay dau phay bang ky tu ket thuc chuoi
		if(line[index]==','){
			if(field_count==PROTOCOL_FIELD_COUNT){ //Qua nhieu tham so
				line[index] = '\0';
				send_error("BAD_ARGUMENT",fields[0]);
				return;
			}
			line[index] = '\0';
			fields[field_count] = &line[index + 1]; //Truong moi bat dau sau dau phay
			field_count = field_count + 1;
		}
	}
	for(index = 1; index<field_count; index++){ //Doi cac tham so sang so
		if(parse_number(fields[index],&numbers[index])!=0){
			send_error("BAD_ARGUMENT",fields[0]);
			return;
		}
	}
	if(history_is_active() && (strcmp(fields[0],"RECORD")==0 || strcmp(fields[0],"STREAM")==0 || strcmp(fields[0],"BENCHMARK")==0 || strcmp(fields[0],"REACTION")==0 || strcmp(fields[0],"MONITOR")==0 || strcmp(fields[0],"MEMORY")==0 || strcmp(fields[0],"SPECTRUM")==0)){ //Cac lenh nay dung DMA hoac doi cau hinh ADC, se lam hong du lieu dang ghi
		send_error("NOT_ALLOWED",fields[0]);
		return;
	}
	if(strcmp(fields[0],"SET")==0){ //SET,<setpoint>
		if(field_count!=2){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(control_set_setpoint(numbers[1])!=0){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else{
			send_ok(fields[0]);
		}
	}
	else if(strcmp(fields[0],"GAIN")==0){ //GAIN,<proportional>,<integral>
		if(field_count!=3){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(control_set_gains(numbers[1],numbers[2])!=0){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else{
			send_ok(fields[0]);
		}
	}
	else if(strcmp(fields[0],"THRESHOLD")==0){ //THRESHOLD,<high>,<low>
		if(field_count!=3){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]>AEGIS_ADC_MAXIMUM || (numbers[2]!=0 && numbers[2]>=numbers[1])){ //High toi da 4095, low phai nho hon high
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else{
			aegis_set_thresholds(numbers[1],numbers[2]);
			send_ok(fields[0]);
		}
	}
	else if(strcmp(fields[0],"RUN")==0){ //RUN
		if(field_count!=1){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(control_start()!=0){ //Dang loi thi khong cho chay
			send_error("NOT_ALLOWED",fields[0]);
		}
		else{
			send_ok(fields[0]);
		}
	}
	else if(strcmp(fields[0],"STOP")==0){ //STOP
		if(field_count!=1){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else{
			control_stop();
			send_ok(fields[0]);
		}
	}
	else if(strcmp(fields[0],"CLEAR")==0){ //CLEAR: xoa loi, ve trang thai STOP
		if(field_count!=1){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else{
			control_stop(); //Sau khi xoa loi khong tu chay lai
			aegis_clear_fault();
			send_ok(fields[0]);
		}
	}
	else if(strcmp(fields[0],"RATE")==0){ //RATE,<rate>
		if(field_count!=2){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]<PROTOCOL_RATE_MINIMUM || numbers[1]>PROTOCOL_RATE_MAXIMUM){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else{
			telemetry_rate = numbers[1];
			send_ok(fields[0]);
		}
	}
	else if(strcmp(fields[0],"STATUS")==0){ //STATUS: tra loi bang 1 dong TELEMETRY
		if(field_count!=1){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else{
			send_telemetry();
		}
	}
	else if(strcmp(fields[0],"CAPTURE")==0){ //CAPTURE,<setpoint>
		if(field_count!=2){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]<CONTROL_SETPOINT_MINIMUM || numbers[1]>CONTROL_SETPOINT_MAXIMUM){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else if(control_is_running()==0){ //Chi bat duoc khi vong dieu khien dang chay
			send_error("NOT_ALLOWED",fields[0]);
		}
		else{
			run_capture(numbers[1]); //Tra loi bang khoi CAPTURE
		}
	}
	else if(strcmp(fields[0],"RECORD")==0){ //RECORD,<channel>
		if(field_count!=2){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]>RECORDER_CHANNEL_MAXIMUM){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else{
			run_record(numbers[1]); //Tra loi bang khoi RECORD
		}
	}
	else if(strcmp(fields[0],"BENCHMARK")==0){ //BENCHMARK,<sample_divider>
		if(field_count!=2){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]<BENCHMARK_DIVIDER_MINIMUM || numbers[1]>BENCHMARK_DIVIDER_MAXIMUM){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else if(control_is_running() || monitoring_motor_is_on()){ //Phep do lam tre vong dieu khien nen chi cho do khi dang dung
			send_error("NOT_ALLOWED",fields[0]);
		}
		else{
			send_benchmark(numbers[1]); //Tra loi bang 3 dong BENCHMARK
		}
	}
	else if(strcmp(fields[0],"STREAM")==0){ //STREAM,<channel>,<seconds>
		if(field_count!=3){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]>STREAM_CHANNEL_MAXIMUM || numbers[2]==0 || numbers[2]>PROTOCOL_STREAM_SECONDS_MAXIMUM){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else if(monitoring_motor_is_on() && numbers[1]!=MONITORING_MICROPHONE_CHANNEL){ //Ghi kenh khac thi khong do duoc dong dien
			send_error("NOT_ALLOWED",fields[0]);
		}
		else{
			run_stream(numbers[1],numbers[2]); //Tra loi bang khoi STREAM
		}
	}
	else if(strcmp(fields[0],"REACTION")==0){ //REACTION,<count>
		if(field_count!=2){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]==0 || numbers[1]>REACTION_COUNT_MAXIMUM){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else if(aegis_is_fault() || monitoring_motor_is_on()){ //Dang co loi that hoac dong co dang chay
			send_error("NOT_ALLOWED",fields[0]);
		}
		else{
			run_reaction(numbers[1]); //Tra loi bang khoi REACTION
		}
	}
	else if(strcmp(fields[0],"MODE")==0){ //MODE,<0|1>: 0 la PI phan mem, 1 la PI phan cung
		if(field_count!=2){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]>1){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else if(control_set_hardware_mode(numbers[1])!=0){ //Phai STOP truoc khi doi
			send_error("NOT_ALLOWED",fields[0]);
		}
		else{
			send_ok(fields[0]);
		}
	}
	else if(strcmp(fields[0],"MONITOR")==0){ //MONITOR,<0|1>: tat hoac bat doc micro va dong dien
		if(field_count!=2){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]>1){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else if(monitoring_motor_is_on()){ //Dong co dang chay thi khong do duoc muc 0 A
			send_error("NOT_ALLOWED",fields[0]);
		}
		else{
			if(numbers[1]){
				monitoring_start();
			}
			else{
				monitoring_stop();
			}
			send_ok(fields[0]);
		}
	}
	else if(strcmp(fields[0],"MOTOR")==0){ //MOTOR,<duty>: duty dong co, phan nghin
		if(field_count!=2){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]>MONITORING_MOTOR_DUTY_MAXIMUM){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else if(monitoring_set_motor_duty(numbers[1])!=0){ //Dang loi hoac chua MONITOR,1
			send_error("NOT_ALLOWED",fields[0]);
		}
		else{
			send_ok(fields[0]);
		}
	}
	else if(strcmp(fields[0],"CURRENT")==0){ //CURRENT,<mA>: gioi han dong dien dong co
		if(field_count!=2){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]<MONITORING_CURRENT_LIMIT_MINIMUM || numbers[1]>MONITORING_CURRENT_LIMIT_MAXIMUM){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else{
			monitoring_set_current_limit(numbers[1]);
			send_ok(fields[0]);
		}
	}
	else if(strcmp(fields[0],"TONE")==0){ //TONE,<Hz>,<mV>: tan so can tim va nguong bao loi, nguong 0 la chi do
		if(field_count!=3){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]<MONITORING_TONE_FREQUENCY_MINIMUM || numbers[1]>MONITORING_TONE_FREQUENCY_MAXIMUM || numbers[2]>MONITORING_TONE_THRESHOLD_MAXIMUM){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else{
			monitoring_set_tone(numbers[1],numbers[2]);
			send_ok(fields[0]);
		}
	}
	else if(strcmp(fields[0],"FILTER")==0){ //FILTER,<0|1>: tat hoac bat bo loc FIR cua micro
		if(field_count!=2){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]>1){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else{
			monitoring_set_filter(numbers[1]);
			send_ok(fields[0]);
		}
	}
	else if(strcmp(fields[0],"HANG")==0){ //HANG,<seconds>: gia lap CPU treo
		if(field_count!=2){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]==0 || numbers[1]>MONITORING_HANG_SECONDS_MAXIMUM){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else{
			send_ok(fields[0]); //Tra loi truoc, vi luc treo khong gui duoc gi
			monitoring_hang(numbers[1]);
		}
	}
	else if(strcmp(fields[0],"MEMORY")==0){ //MEMORY: thu SDRAM
		if(field_count!=1){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else{
			run_memory_test(); //Tra loi bang 1 dong MEMORY
		}
	}
	else if(strcmp(fields[0],"HISTORY")==0){ //HISTORY,<0|1>: dung hoac bat dau ghi 3 kenh vao SDRAM
		if(field_count!=2){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]>1){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else if(numbers[1]==0){
			send_ok(fields[0]);
			if(history_is_active()){
				history_stop();
				send_history_end();
			}
		}
		else if(history_is_active() || monitoring_is_active()==0 || aegis_is_fault()){ //Phai MONITOR,1 truoc de do du 3 kenh
			send_error("NOT_ALLOWED",fields[0]);
		}
		else{
			history_start();
			send_ok(fields[0]);
		}
	}
	else if(strcmp(fields[0],"REPLAY")==0){ //REPLAY,<channel>,<milliseconds>,<step>: xem lai tu truoc diem cuoi bao nhieu ms
		if(field_count!=4){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]>HISTORY_CHANNEL_MAXIMUM || numbers[3]==0 || numbers[3]>HISTORY_STEP_MAXIMUM){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else{
			run_replay(numbers[1],numbers[2],numbers[3]); //Tra loi bang khoi RECORD
		}
	}
	else if(strcmp(fields[0],"SPECTRUM")==0){ //SPECTRUM,<channel>,<0|1>: pho cua 1 kenh, 1 la so sanh voi CPU
		if(field_count!=3){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]>RECORDER_CHANNEL_MAXIMUM || numbers[2]>1){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else{
			run_spectrum(numbers[1],numbers[2]); //Tra loi bang khoi SPECTRUM
		}
	}
	else if(strcmp(fields[0],"CLAP")==0){ //CLAP,<mV>: dung khi nghe tieng vo tay, nguong 0 la chi do bien do
		if(field_count!=2){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]>MONITORING_CLAP_THRESHOLD_MAXIMUM){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else{
			monitoring_set_clap(numbers[1]);
			send_ok(fields[0]);
		}
	}
	else if(strcmp(fields[0],"OPEN")==0){ //OPEN,<mA>: dong nho nhat khi dong co chay, 0 la khong kiem tra
		if(field_count!=2){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]>MONITORING_MINIMUM_CURRENT_MAXIMUM){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else{
			monitoring_set_minimum_current(numbers[1]);
			send_ok(fields[0]);
		}
	}
	else if(strcmp(fields[0],"ADC")==0){ //ADC,<0|1>: ngung hoac cho ADC lay mau tiep, de thu phat hien ADC hong
		if(field_count!=2){
			send_error("BAD_ARGUMENT",fields[0]);
		}
		else if(numbers[1]>1){
			send_error("OUT_OF_RANGE",fields[0]);
		}
		else{
			if(numbers[1]){
				aegis_enable(AEGIS_CONTROL_ADC_ENABLE);
			}
			else{
				aegis_disable(AEGIS_CONTROL_ADC_ENABLE);
			}
			send_ok(fields[0]);
		}
	}
	else{ //Lenh khong co trong giao thuc
		send_error("UNKNOWN_COMMAND",fields[0]);
	}
}

static void receive_character(char character){ //Gom ky tu thanh dong, du dong thi thuc hien
	if(character=='\r'){ //Bo qua ky tu ve dau dong cua Windows
		return;
	}
	if(character=='\n'){ //Het dong
		if(line_too_long){
			send_error("LINE_TOO_LONG","");
		}
		else if(line_length>0){ //Bo qua dong rong
			line[line_length] = '\0'; //Ket thuc chuoi
			execute_line();
		}
		line_length = 0; //Chuan bi dong moi
		line_too_long = 0;
		return;
	}
	if(line_length<PROTOCOL_LINE_LENGTH - 1){ //Con cho trong bo dem, chua 1 o cho ky tu ket thuc
		line[line_length] = character;
		line_length = line_length + 1;
	}
	else{
		line_too_long = 1; //Bo qua phan con lai cua dong
	}
}

void protocol_initialize(void){
	alt_putstr("INFO,");
	alt_putstr(PROTOCOL_FIRMWARE_NAME);
	alt_putchar(',');
	alt_putstr(PROTOCOL_FIRMWARE_VERSION);
	alt_putchar(',');
	print_hexadecimal(IORD(SYSTEM_ID_BASE,0)); //ID phan cung, vi du AE015001
	alt_putchar('\n');
	last_telemetry_time = control_get_milliseconds(); //Bat dau dem chu ky TELEMETRY
}

void protocol_poll(void){
	unsigned int data = unread_data; //Uu tien ky tu nhan duoc trong luc STREAM
	unsigned int now; //Thoi gian hien tai, ms
	unread_data = 0;
	if((data&ALTERA_AVALON_JTAG_UART_DATA_RVALID_MSK)==0){ //Khong co ky tu cho san
		data = IORD_ALTERA_AVALON_JTAG_UART_DATA(JTAG_UART_BASE); //Doc thanh ghi DATA, lay ra 1 ky tu neu co
	}
	if(data&ALTERA_AVALON_JTAG_UART_DATA_RVALID_MSK){ //Bit RVALID bang 1: co ky tu hop le
		receive_character(data&ALTERA_AVALON_JTAG_UART_DATA_DATA_MSK); //8 bit thap la ky tu
	}
	if(aegis_is_fault()){ //Dang loi
		if(fault_reported==0 && output_has_space()){ //Loi moi, chua bao, va terminal dang doc
			send_fault();
			fault_reported = 1;
		}
	}
	else{
		fault_reported = 0; //Loi da duoc xoa (lenh CLEAR hoac KEY3), san sang bao loi tiep theo
	}
	now = control_get_milliseconds();
	if(now - last_telemetry_time>=1000/telemetry_rate){ //Den luc gui TELEMETRY
		last_telemetry_time = now;
		if(output_has_space()){ //Khong co terminal thi bo qua dong nay, khong cho
			send_telemetry();
			monitor_pending = monitoring_is_active(); //Dang giam sat thi gui them 1 dong MONITOR
		}
	}
	if(monitor_pending && output_has_space()){ //Cho dong TELEMETRY gui xong moi gui tiep
		send_monitor();
		monitor_pending = 0;
	}
	if(history_poll()){ //Co loi va da ghi them 1 giay
		send_history_end();
	}
}
