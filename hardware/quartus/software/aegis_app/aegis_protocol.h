#ifndef AEGIS_PROTOCOL_H //Chong include 2 lan
#define AEGIS_PROTOCOL_H

#define PROTOCOL_FIRMWARE_NAME "AEGIS" //Ten firmware trong dong INFO
#define PROTOCOL_FIRMWARE_VERSION "0.2.0" //Phien ban firmware trong dong INFO
#define PROTOCOL_LINE_LENGTH 64 //Do dai toi da 1 dong, tinh ca ky tu ket thuc
#define PROTOCOL_DEFAULT_RATE 20 //So dong TELEMETRY moi giay
#define PROTOCOL_RATE_MINIMUM 1 //Toc do nho nhat cua lenh RATE
#define PROTOCOL_RATE_MAXIMUM 50 //Toc do lon nhat cua lenh RATE

void protocol_initialize(void); //Gui dong INFO
void protocol_poll(void); //Goi lien tuc trong vong lap chinh: nhan lenh, gui FAULT va TELEMETRY

#endif
