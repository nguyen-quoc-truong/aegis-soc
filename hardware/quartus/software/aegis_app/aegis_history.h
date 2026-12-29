#ifndef AEGIS_HISTORY_H //Chong include 2 lan
#define AEGIS_HISTORY_H

#define HISTORY_SAMPLE_COUNT 8000 //So mau nhieu nhat trong 1 lan REPLAY
#define HISTORY_CHANNEL_MAXIMUM 2 //Kenh 0 dien ap, kenh 1 micro, kenh 2 dong dien
#define HISTORY_STEP_MAXIMUM 2000 //Lay 1 mau bo nhieu mau, de xem ca doan dai

typedef struct{ //Tong ket cua 1 lan ghi
	unsigned int duration; //Do dai doan con giu duoc, ms
	unsigned int fault_offset; //Loi xay ra truoc diem cuoi bao nhieu ms, 0 la khong co loi
	unsigned int lost_count; //So mau DMA lam mat
}history_summary;

unsigned int history_test_memory(unsigned int *tested_count); //Thu SDRAM, tra ve so tu doc sai
void history_start(void); //DMA ghi lien tuc 3 kenh vao SDRAM, day thi ghi de phan cu nhat
void history_stop(void); //Dung ghi, giu du lieu de xem lai
int history_is_active(void); //Tra ve 1 neu dang ghi
int history_poll(void); //Goi trong vong lap chinh: co loi thi ghi them 1 giay roi dung, tra ve 1 khi vua dung
void history_get_summary(history_summary *summary); //Tong ket cua lan ghi gan nhat
int history_select(unsigned int channel,unsigned int milliseconds,unsigned int step); //Chon doan xem lai, bat dau truoc diem cuoi milliseconds, tra ve so mau hoac -1 neu ngoai pham vi
unsigned int history_get_sample(void); //Mau ke tiep cua doan da chon
unsigned int history_get_period(void); //Khoang cach giua 2 mau cua doan da chon, ns

#endif
