#ifndef AEGIS_OLED_H //Chong include 2 lan
#define AEGIS_OLED_H

#define OLED_ADDRESS_PRIMARY 0x3C //Dia chi I2C thuong gap cua module OLED
#define OLED_ADDRESS_SECONDARY 0x3D //Dia chi I2C khi chan SA0 cua module noi len muc 1
#define OLED_WIDTH 128 //So cot diem anh
#define OLED_PAGE_COUNT 8 //64 dong diem anh chia thanh 8 trang, moi trang cao 8 diem
#define OLED_CHARACTER_WIDTH 6 //5 cot chu cong 1 cot trong
#define OLED_COLUMN_COUNT 21 //So ky tu tren 1 dong: 128/6
#define OLED_I2C_SPEED 100000 //100 kHz, an toan khi chi co dien tro keo len yeu

int oled_initialize(void); //Tim man hinh o 0x3C hoac 0x3D va khoi tao, tra ve -1 neu khong tim thay
void oled_clear(void); //Xoa toan bo man hinh
void oled_print(unsigned int row,unsigned int column,const char *text); //In chuoi tai dong 0 den 7, cot ky tu 0 den 20
void oled_print_number(unsigned int row,unsigned int column,unsigned int value,unsigned int width); //In so canh phai trong width ky tu, phia truoc la dau cach

#endif
