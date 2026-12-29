#include "aegis_driver.h" //Driver IP AEGIS
#include "aegis_control.h" //control_start, control_is_running
#include "aegis_fault.h" //fault_get_count, fault_get_reaction_nanoseconds
#include "aegis_monitoring.h" //monitoring_restore_sampling
#include "aegis_reaction.h" //Khai bao cua module nay

#define REACTION_SAMPLE_DIVIDER 503 //So nguyen to, de thoi diem loi roi deu vao moi vi tri cua chu ky 1 ms
#define REACTION_TIMEOUT_CYCLES 500000 //Cho 1 lan loi toi da 10 ms

static unsigned int reaction_times[REACTION_COUNT_MAXIMUM]; //Ket qua tung lan do, ns

int reaction_measure(unsigned int count){
	unsigned int high; //Nguong tren truoc khi do, mV
	unsigned int low; //Nguong duoi truoc khi do, mV
	unsigned int fault_count; //So lan loi truoc lan do nay
	unsigned int start; //Thoi diem bat dau cho, chu ky clock
	unsigned int index; //Bien chay
	int was_running = control_is_running(); //Nho trang thai de tra lai
	int result = 0; //0 la thanh cong
	aegis_read_thresholds(&high,&low);
	aegis_set_sample_divider(REACTION_SAMPLE_DIVIDER);
	for(index = 0; index<count && result==0; index++){
		fault_count = fault_get_count();
		start = aegis_read_timestamp();
		aegis_set_thresholds(high,AEGIS_ADC_MAXIMUM); //Nguong duoi 4095 mV: gia tri trung binh ke tiep chac chan gay loi
		while(fault_get_count()==fault_count && result==0){ //Ham ngat loi tu tang bo dem nay
			if(aegis_read_timestamp() - start>=REACTION_TIMEOUT_CYCLES){
				result = -1; //ADC khong chay hoac ngat khong hoat dong
			}
		}
		reaction_times[index] = fault_get_reaction_nanoseconds(); //Ham ngat da tinh tu FAULT_TIME
		aegis_set_thresholds(high,low); //Tra lai nguong truoc khi xoa loi
		aegis_clear_fault();
		if(was_running){ //Ham ngat loi da dung vong dieu khien
			control_start();
		}
	}
	monitoring_restore_sampling(); //Tra lai cau hinh binh thuong
	return result;
}

unsigned int reaction_get_nanoseconds(unsigned int index){
	return reaction_times[index];
}
