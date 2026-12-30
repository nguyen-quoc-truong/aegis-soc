#ifndef AEGIS_CONTROL_H //Chong include 2 lan
#define AEGIS_CONTROL_H

#define CONTROL_CHANNEL 0 //Kenh PWM va kenh ADC cua vong kin
#define CONTROL_SETPOINT_MINIMUM 300 //Diem dat nho nhat, mV
#define CONTROL_SETPOINT_MAXIMUM 3000 //Diem dat lon nhat, mV
#define CONTROL_DEFAULT_SETPOINT 1650 //Diem dat mac dinh, mV
#define CONTROL_GAIN_SCALE 1000 //Kp va Ki duoc nhan 1000 de tinh bang so nguyen
#define CONTROL_GAIN_MAXIMUM 100000 //Gioi han he so theo giao thuc serial
#define CONTROL_DEFAULT_PROPORTIONAL_GAIN 300 //Kp = 0.3
#define CONTROL_DEFAULT_INTEGRAL_GAIN 30 //Ki = 0.03 moi chu ky 1 ms, tuong ung Ti = 10 ms

void control_initialize(void); //Dang ky ham xu ly ngat va chay timer 1 ms
int control_start(void); //Bat vong dieu khien, tra ve -1 neu dang co loi
void control_stop(void); //Tat vong dieu khien va dong co, duty ve 0
int control_set_hardware_mode(int enable); //1: PI do phan cung tinh, 0: PI phan mem, tra ve -1 neu dang chay
int control_is_running(void); //Tra ve 1 neu vong dieu khien dang chay
int control_set_setpoint(unsigned int value); //Doi diem dat, tra ve -1 neu ngoai khoang cho phep
int control_set_gains(unsigned int proportional,unsigned int integral); //Doi Kp, Ki (da nhan 1000), tra ve -1 neu qua lon
unsigned int control_get_setpoint(void); //Diem dat hien tai, mV
unsigned int control_get_measured(void); //Gia tri do moi nhat, mV
unsigned int control_get_duty(void); //Duty hien tai, phan nghin
unsigned int control_get_milliseconds(void); //So ms tu luc khoi dong, dem trong ngat timer
void control_advance_milliseconds(unsigned int duration); //Bu lai thoi gian ngat timer khong chay duoc
const char *control_get_fault_name(void); //Ten loi do firmware bao: CONTROL, ADC hoac SOFTWARE

#endif
