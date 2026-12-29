#ifndef AEGIS_SPECTRUM_H //Chong include 2 lan
#define AEGIS_SPECTRUM_H

#define SPECTRUM_SAMPLE_COUNT 1024 //So mau cua 1 lan FFT
#define SPECTRUM_BIN_COUNT 512 //So tan so tinh duoc
#define SPECTRUM_BIN_MILLIHERTZ 81380 //Khoang cach giua 2 tan so: 1 / (1024 x 12 us) = 81,38 Hz

int spectrum_measure(unsigned int channel); //Do 1 kenh roi tinh pho bang phan cung, tra ve -1 neu khong xong
unsigned int spectrum_get_amplitude(unsigned int bin); //Bien do cua 1 tan so, mV nhan 16
unsigned int spectrum_get_hardware_cycles(void); //Thoi gian mach FFT tinh, chu ky clock
unsigned int spectrum_get_total_cycles(void); //Thoi gian ke ca CPU chep mau vao va doc ket qua ra
void spectrum_run_software(void); //Tinh lai cung bo mau bang CPU de so sanh
unsigned int spectrum_get_software_cycles(void); //Thoi gian CPU tinh, 0 neu chua chay
unsigned int spectrum_get_largest_difference(void); //Chenh lech lon nhat giua 2 cach, mV

#endif
