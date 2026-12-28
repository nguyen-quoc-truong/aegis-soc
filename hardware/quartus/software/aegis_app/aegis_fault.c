#include "system.h" //DATA_ACQUISITION_CONTROLLER_IRQ
#include "sys/alt_irq.h" //alt_ic_isr_register
#include "aegis_driver.h" //Driver IP AEGIS
#include "aegis_control.h" //control_stop
#include "aegis_fault.h" //Khai bao cua module nay

static volatile unsigned int fault_count = 0; //So lan loi
static volatile unsigned int reaction_cycles = 0; //Thoi gian phan ung cua CPU lan gan nhat, chu ky clock

static void fault_interrupt(void *context){ //Ham xu ly ngat IRQ 0, uu tien cao nhat trong he thong
	unsigned int now = aegis_read_timestamp(); //Doc thoi gian ngay khi vao ngat, truoc moi viec khac
	unsigned int status = aegis_read_interrupt_status(); //Nguon ngat dang bat
	aegis_fault_log log; //Thong tin loi do IP chot lai
	aegis_clear_interrupts(status&AEGIS_INTERRUPT_FAULT); //Chi xoa co loi, giu lai co cua DMA cho aegis_recorder
	if(status&AEGIS_INTERRUPT_FAULT){ //Ngat do loi
		control_stop(); //Dung vong dieu khien ngay, khong cho toi ngat timer ke tiep
		aegis_read_fault_log(&log);
		reaction_cycles = now - log.time; //Phep tru khong dau van dung khi bo dem tran
		fault_count = fault_count + 1;
	}
}

void fault_attach_interrupt(void){
	alt_ic_isr_register(DATA_ACQUISITION_CONTROLLER_IRQ_INTERRUPT_CONTROLLER_ID,DATA_ACQUISITION_CONTROLLER_IRQ,fault_interrupt,0,0); //Dang ky ham xu ly ngat truoc
	aegis_enable_interrupts(AEGIS_INTERRUPT_FAULT); //Roi moi cho phep IP gui ngat
}

void fault_initialize(void){
	aegis_set_thresholds(FAULT_DEFAULT_THRESHOLD_HIGH,FAULT_DEFAULT_THRESHOLD_LOW); //Fail-safe hoat dong ngay tu khi khoi dong
	aegis_clear_interrupts(AEGIS_INTERRUPT_FAULT); //Xoa co ngat con sot
	fault_attach_interrupt(); //Dang ky ngat IRQ 0
}

unsigned int fault_get_count(void){
	return fault_count;
}

unsigned int fault_get_reaction_nanoseconds(void){
	return reaction_cycles*FAULT_NANOSECONDS_PER_CYCLE; //Doi chu ky clock ra ns
}
