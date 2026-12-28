#ifndef AEGIS_RECORDER_H //Chong include 2 lan
#define AEGIS_RECORDER_H

#include "aegis_driver.h" //AEGIS_NANOSECONDS_PER_CYCLE

#define RECORDER_CHANNEL_MAXIMUM 7 //LTC2308 co kenh 0 den 7
#define RECORDER_SAMPLE_DIVIDER 300 //Lay mau moi 6 us, 2 kenh luan phien nen moi kenh 12 us
#define RECORDER_SAMPLE_COUNT 8000 //So mau cua kenh duoc chon trong 1 lan ghi, 96 ms
#define RECORDER_PERIOD_NANOSECONDS (2*RECORDER_SAMPLE_DIVIDER*AEGIS_NANOSECONDS_PER_CYCLE) //12000 ns

int recorder_capture(unsigned int channel); //Ghi 1 doan mau tho bang DMA, tra ve -1 neu DMA khong bao xong
unsigned int recorder_get_sample(unsigned int index); //Mau thu index cua kenh da ghi, mau cu nhat co index 0
unsigned int recorder_get_lost_count(void); //So mau DMA lam mat trong lan ghi gan nhat

#endif
