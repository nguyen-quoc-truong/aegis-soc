#ifndef AEGIS_BENCHMARK_H //Chong include 2 lan
#define AEGIS_BENCHMARK_H

#define BENCHMARK_METHOD_CPU 0 //CPU nhan ngat va doc tung mau
#define BENCHMARK_METHOD_FIFO 1 //CPU nhan ngat khi FIFO day mot nua roi doc ca loat
#define BENCHMARK_METHOD_DMA 2 //DMA tu ghi vao bo nho
#define BENCHMARK_METHOD_COUNT 3 //So cach lay mau duoc so sanh
#define BENCHMARK_DIVIDER_MINIMUM 300 //Lay mau moi 6 us, nhanh nhat IP cho phep
#define BENCHMARK_DIVIDER_MAXIMUM 5000 //Lay mau moi 100 us

typedef struct{ //Ket qua do cua 1 cach lay mau
	unsigned int expected_count; //So mau ADC da do trong thoi gian thu
	unsigned int received_count; //So mau da vao toi bo nho
	unsigned int load; //Phan CPU bi chiem de lay mau, phan nghin
	unsigned int missed_control_count; //So lan vong dieu khien 1 ms khong chay duoc
}benchmark_result;

void benchmark_run(unsigned int divider,benchmark_result *results); //Do ca 3 cach, results co BENCHMARK_METHOD_COUNT phan tu

#endif
