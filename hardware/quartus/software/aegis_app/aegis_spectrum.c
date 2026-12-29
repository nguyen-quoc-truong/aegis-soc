#include "system.h" //SPECTRUM_ANALYZER_BASE
#include "io.h" //IORD, IOWR
#include "aegis_driver.h" //aegis_read_timestamp
#include "aegis_recorder.h" //Lay mau bang DMA
#include "aegis_spectrum.h" //Khai bao cua module nay

#define SPECTRUM_REGISTER_CONTROL 0x400 //Ghi 1 de bat dau, doc bit 0 la dang tinh
#define SPECTRUM_REGISTER_CYCLE_COUNT 0x401 //Thoi gian tinh
#define SPECTRUM_TIMEOUT_CYCLES 250000 //5 ms, binh thuong chi mat duoi 1 ms
#define SPECTRUM_STAGE_COUNT 10 //1024 = 2 mu 10
#define SPECTRUM_TABLE_SCALE 16384 //Bang sin nhan 16384

static const short quarter_sine[257] = { //sin(pi/2 x i / 256) nhan 16384, chi dung cho cach tinh bang CPU
	0,101,201,302,402,503,603,704,804,904,1005,1105,1205,1306,1406,1506,
	1606,1706,1806,1906,2006,2105,2205,2305,2404,2503,2603,2702,2801,2900,2999,3098,
	3196,3295,3393,3492,3590,3688,3786,3883,3981,4078,4176,4273,4370,4467,4563,4660,
	4756,4852,4948,5044,5139,5235,5330,5425,5520,5614,5708,5803,5897,5990,6084,6177,
	6270,6363,6455,6547,6639,6731,6823,6914,7005,7096,7186,7276,7366,7456,7545,7635,
	7723,7812,7900,7988,8076,8163,8250,8337,8423,8509,8595,8680,8765,8850,8935,9019,
	9102,9186,9269,9352,9434,9516,9598,9679,9760,9841,9921,10001,10080,10159,10238,10316,
	10394,10471,10549,10625,10702,10778,10853,10928,11003,11077,11151,11224,11297,11370,11442,11514,
	11585,11656,11727,11797,11866,11935,12004,12072,12140,12207,12274,12340,12406,12472,12537,12601,
	12665,12729,12792,12854,12916,12978,13039,13100,13160,13219,13279,13337,13395,13453,13510,13567,
	13623,13678,13733,13788,13842,13896,13949,14001,14053,14104,14155,14206,14256,14305,14354,14402,
	14449,14497,14543,14589,14635,14680,14724,14768,14811,14854,14896,14937,14978,15019,15059,15098,
	15137,15175,15213,15250,15286,15322,15357,15392,15426,15460,15493,15525,15557,15588,15619,15649,
	15679,15707,15736,15763,15791,15817,15843,15868,15893,15917,15941,15964,15986,16008,16029,16049,
	16069,16088,16107,16125,16143,16160,16176,16192,16207,16221,16235,16248,16261,16273,16284,16295,
	16305,16315,16324,16332,16340,16347,16353,16359,16364,16369,16373,16376,16379,16381,16383,16384,
	16384
};
static unsigned short samples[SPECTRUM_SAMPLE_COUNT]; //Mau dang phan tich, mV
static unsigned short amplitudes[SPECTRUM_BIN_COUNT]; //Ket qua cua phan cung, mV nhan 16
static short real_part[SPECTRUM_SAMPLE_COUNT]; //Phan thuc khi CPU tinh
static short imaginary_part[SPECTRUM_SAMPLE_COUNT]; //Phan ao khi CPU tinh
static unsigned int hardware_cycles = 0; //Thoi gian mach FFT tinh
static unsigned int total_cycles = 0; //Ke ca chep du lieu
static unsigned int software_cycles = 0; //Thoi gian CPU tinh
static unsigned int largest_difference = 0; //Chenh lech lon nhat, mV

int spectrum_measure(unsigned int channel){
	unsigned int start; //Thoi diem bat dau, chu ky clock
	unsigned int index; //Bien chay
	software_cycles = 0; //Ket qua CPU cu khong con dung
	largest_difference = 0;
	if(recorder_capture(channel)!=0){ //DMA khong bao xong
		return -1;
	}
	for(index = 0; index<SPECTRUM_SAMPLE_COUNT; index++){
		samples[index] = recorder_get_sample(index); //1024 mau dau, dai 12,3 ms
	}
	start = aegis_read_timestamp();
	for(index = 0; index<SPECTRUM_SAMPLE_COUNT; index++){
		IOWR(SPECTRUM_ANALYZER_BASE,index,samples[index]); //Chep vao IP
	}
	IOWR(SPECTRUM_ANALYZER_BASE,SPECTRUM_REGISTER_CONTROL,1); //Bat dau
	while(IORD(SPECTRUM_ANALYZER_BASE,SPECTRUM_REGISTER_CONTROL)&1){ //Cho tinh xong
		if(aegis_read_timestamp() - start>=SPECTRUM_TIMEOUT_CYCLES*4){ //IP khong tra loi
			return -1;
		}
	}
	for(index = 0; index<SPECTRUM_BIN_COUNT; index++){
		amplitudes[index] = IORD(SPECTRUM_ANALYZER_BASE,index); //Doc ket qua
	}
	total_cycles = aegis_read_timestamp() - start;
	hardware_cycles = IORD(SPECTRUM_ANALYZER_BASE,SPECTRUM_REGISTER_CYCLE_COUNT);
	return 0;
}

static int sine_value(unsigned int index){ //sin(2 x pi x index / 1024) nhan 16384, index tu 0 den 1023
	if(index>=512){ //Nua sau bang am nua dau
		return -sine_value(index - 512);
	}
	if(index>256){ //Doi xung qua pi/2
		return quarter_sine[512 - index];
	}
	return quarter_sine[index];
}

static unsigned int square_root(unsigned int value){ //Khai can so nguyen, khong can phep nhan
	unsigned int root = 0; //Ket qua
	unsigned int bit = 1u<<30; //Bit dang thu
	while(bit!=0){
		if(value>=root + bit){
			value = value - (root + bit);
			root = (root>>1) + bit;
		}
		else{
			root = root>>1;
		}
		bit = bit>>2;
	}
	return root;
}

static void software_load(void){ //Tru muc mot chieu, nhan cua so Hann, xep theo thu tu dao bit
	unsigned int sum = 0; //Tong de tinh muc mot chieu
	unsigned int index; //So thu tu mau
	unsigned int reversed = 0; //So thu tu sau khi dao bit
	unsigned int bit; //Bien chay khi dao bit
	int offset; //Muc mot chieu
	int window; //2 lan cua so Hann, nhan 16384
	for(index = 0; index<SPECTRUM_SAMPLE_COUNT; index++){
		sum = sum + samples[index];
	}
	offset = sum/SPECTRUM_SAMPLE_COUNT;
	for(index = 0; index<SPECTRUM_SAMPLE_COUNT; index++){
		window = SPECTRUM_TABLE_SCALE - sine_value((index + 256)%SPECTRUM_SAMPLE_COUNT); //cos(x) = sin(x + pi/2)
		real_part[reversed] = (((int)samples[index] - offset)*window)>>12; //Giu 3 bit sau dau phay
		imaginary_part[reversed] = 0;
		bit = SPECTRUM_SAMPLE_COUNT/2; //Cong 1 theo thu tu bit nguoc
		while(reversed&bit){
			reversed = reversed^bit;
			bit = bit>>1;
		}
		reversed = reversed|bit;
	}
}

static void software_transform(void){ //10 tang canh buom, chia 2 sau moi tang de khong tran
	unsigned int stage; //Tang dang tinh
	unsigned int half; //Khoang cach giua 2 so phuc
	unsigned int position; //Vi tri trong nhom
	unsigned int top; //So phuc tren
	unsigned int bottom; //So phuc duoi
	int cosine; //He so quay
	int sine;
	int rotated_real; //So phuc duoi nhan he so quay
	int rotated_imaginary;
	for(stage = 0; stage<SPECTRUM_STAGE_COUNT; stage++){
		half = 1u<<stage;
		for(position = 0; position<half; position++){
			sine = sine_value(position<<(9 - stage));
			cosine = sine_value((position<<(9 - stage)) + 256);
			for(top = position; top<SPECTRUM_SAMPLE_COUNT; top = top + 2*half){
				bottom = top + half;
				rotated_real = (real_part[bottom]*cosine + imaginary_part[bottom]*sine + 8192)>>14;
				rotated_imaginary = (imaginary_part[bottom]*cosine - real_part[bottom]*sine + 8192)>>14;
				real_part[bottom] = (real_part[top] - rotated_real)>>1;
				imaginary_part[bottom] = (imaginary_part[top] - rotated_imaginary)>>1;
				real_part[top] = (real_part[top] + rotated_real)>>1;
				imaginary_part[top] = (imaginary_part[top] + rotated_imaginary)>>1;
			}
		}
	}
}

void spectrum_run_software(void){
	unsigned int start = aegis_read_timestamp(); //Thoi diem bat dau
	unsigned int index; //Tan so dang tinh
	unsigned int difference; //Chenh lech voi phan cung, mV nhan 16
	unsigned int power; //Binh phuong bien do
	software_load();
	software_transform();
	for(index = 0; index<SPECTRUM_BIN_COUNT; index++){
		power = real_part[index]*real_part[index] + imaginary_part[index]*imaginary_part[index];
		real_part[index] = square_root(power<<6); //mV nhan 16
	}
	software_cycles = aegis_read_timestamp() - start;
	largest_difference = 0;
	for(index = 0; index<SPECTRUM_BIN_COUNT; index++){ //So sanh khong tinh vao thoi gian
		if((unsigned short)real_part[index]>amplitudes[index]){
			difference = (unsigned short)real_part[index] - amplitudes[index];
		}
		else{
			difference = amplitudes[index] - (unsigned short)real_part[index];
		}
		if(difference>largest_difference){
			largest_difference = difference;
		}
	}
	largest_difference = (largest_difference + 8)/16; //Doi ra mV
}

unsigned int spectrum_get_amplitude(unsigned int bin){
	return amplitudes[bin];
}

unsigned int spectrum_get_hardware_cycles(void){
	return hardware_cycles;
}

unsigned int spectrum_get_total_cycles(void){
	return total_cycles;
}

unsigned int spectrum_get_software_cycles(void){
	return software_cycles;
}

unsigned int spectrum_get_largest_difference(void){
	return largest_difference;
}
