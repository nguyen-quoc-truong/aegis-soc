#ifndef AEGIS_USER_INTERFACE_H //Chong include 2 lan
#define AEGIS_USER_INTERFACE_H

#define USER_INTERFACE_SETPOINT_STEP 100 //Moi lan nhan KEY1 hoac KEY2 doi diem dat 100 mV
#define USER_INTERFACE_REFRESH_MILLISECONDS 100 //Cap nhat HEX va LED 10 lan moi giay

void user_interface_initialize(void); //Tat HEX va LED, dang ky ngat nut nhan
void user_interface_poll(void); //Goi lien tuc trong vong lap chinh: xu ly nut da nhan, cap nhat HEX va LED

#endif
