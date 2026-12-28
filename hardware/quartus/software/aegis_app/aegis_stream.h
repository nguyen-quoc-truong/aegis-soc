#ifndef AEGIS_STREAM_H //Chong include 2 lan
#define AEGIS_STREAM_H

#include "system.h" //SAMPLE_MEMORY_SPAN
#include "aegis_driver.h" //AEGIS_NANOSECONDS_PER_CYCLE

#define STREAM_CHANNEL_MAXIMUM 7 //LTC2308 co kenh 0 den 7
#define STREAM_SAMPLE_DIVIDER 300 //Lay mau moi 6 us, 2 kenh luan phien nen moi kenh 12 us
#define STREAM_PERIOD_NANOSECONDS (2*STREAM_SAMPLE_DIVIDER*AEGIS_NANOSECONDS_PER_CYCLE) //12000 ns
#define STREAM_LENGTH_WORDS (SAMPLE_MEMORY_SPAN/4) //Ca vung nho: 8192 tu
#define STREAM_BLOCK_SAMPLES (STREAM_LENGTH_WORDS/2) //Moi nua co 4096 mau cua kenh duoc chon, dai 49 ms

typedef struct{ //Ket qua xu ly 1 nua vung nho
	unsigned int minimum; //Dien ap nho nhat, mV
	unsigned int maximum; //Dien ap lon nhat, mV
	unsigned int mean; //Dien ap trung binh, mV
	unsigned int crossing_count; //Tong so lan tin hieu di len qua muc giua, tu luc bat dau
	unsigned int crossing_position; //So thu tu mau cua lan di len gan nhat, tu luc bat dau
	unsigned int busy_cycles; //Thoi gian CPU xu ly nua nay, chu ky clock
}stream_block;

void stream_start(unsigned int channel); //Bat DMA ghi vong lien tuc
int stream_block_is_ready(void); //Tra ve 1 neu DMA vua ghi xong nua dang cho
void stream_process_block(stream_block *block); //Xu ly nua vua xong trong luc DMA ghi nua kia
void stream_stop(void); //Dung DMA, tra lai cau hinh binh thuong
unsigned int stream_get_overrun_count(void); //So lan CPU xu ly khong kip, DMA da quay lai ghi de
unsigned int stream_get_lost_count(void); //So mau DMA lam mat tu luc bat dau

#endif
