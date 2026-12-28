#ifndef AEGIS_FAULT_H //Chong include 2 lan
#define AEGIS_FAULT_H

#define FAULT_DEFAULT_THRESHOLD_HIGH 3200 //Nguong tren mac dinh, mV, lon hon diem dat toi da 3000 mV
#define FAULT_DEFAULT_THRESHOLD_LOW 0 //Tat nguong duoi
#define FAULT_NANOSECONDS_PER_CYCLE 20 //Clock 50 MHz

void fault_initialize(void); //Dat nguong mac dinh, dang ky ngat IRQ 0 va bat ngat FAULT cua IP
void fault_attach_interrupt(void); //Dang ky lai ngat loi, goi sau khi module khac muon IRQ 0
unsigned int fault_get_count(void); //So lan loi tu luc khoi dong
unsigned int fault_get_reaction_nanoseconds(void); //Thoi gian tu luc IP chot loi den luc CPU vao ham xu ly ngat, lan loi gan nhat

#endif
