#include "system.h" //SAMPLE_MEMORY_BASE, DATA_ACQUISITION_CONTROLLER_IRQ
#include "io.h" //IOWR_16DIRECT
#include "sys/alt_irq.h" //alt_ic_isr_register, alt_irq_disable_all
#include "aegis_driver.h" //Driver IP AEGIS
#include "aegis_control.h" //control_get_milliseconds
#include "aegis_fault.h" //fault_attach_interrupt
#include "aegis_benchmark.h" //Khai bao cua module nay

#define BENCHMARK_DURATION_CYCLES 2500000 //Moi cach do trong 50 ms
#define BENCHMARK_GUARD_CYCLES 2750000 //Qua 55 ms thi ham ngat tu tat, phong khi CPU bi ngat chiem het
#define BENCHMARK_SETTLE_CYCLES 5000 //Cho 100 us de lan do cuoi va ngat cuoi xong
#define BENCHMARK_LOAD_SCALE 1000 //Tai CPU tinh theo phan nghin

static volatile unsigned int active_interrupt = 0; //Nguon ngat cua cach dang do
static volatile unsigned int start_time = 0; //Thoi diem bat dau do, chu ky clock
static volatile unsigned int received_count = 0; //So mau CPU da chep vao bo nho

static void store_sample(unsigned int value){ //Chep 1 mau vao bo nho, moi mau 2 byte
	IOWR_16DIRECT(SAMPLE_MEMORY_BASE,2*received_count,value);
	received_count = received_count + 1;
}

static void empty_fifo(void){ //Chep het cac mau dang co trong FIFO
	unsigned int count; //So mau con phai doc
	for(count = aegis_fifo_count(); count>0; count--){
		store_sample(aegis_read_fifo(0));
	}
}

static void benchmark_interrupt(void *context){ //Ham xu ly ngat dung tam thay cho ham xu ly loi
	if(aegis_read_timestamp() - start_time>=BENCHMARK_GUARD_CYCLES){ //CPU khong con thoi gian chay vong lap chinh
		aegis_enable_interrupts(0);
		return;
	}
	if(active_interrupt==AEGIS_INTERRUPT_NEW_AVERAGE){ //Cach 1: moi mau 1 ngat
		store_sample(aegis_read_average());
		aegis_clear_interrupts(AEGIS_INTERRUPT_NEW_AVERAGE); //Doc roi moi xoa, mau den giua chung duoc tinh la mat
	}
	else{ //Cach 2: moi nua FIFO 1 ngat
		aegis_clear_interrupts(AEGIS_INTERRUPT_FIFO_HALF_FULL); //Xoa truoc khi doc de khong bo sot lan day ke tiep
		empty_fifo();
	}
}

static void wait_cycles(unsigned int cycles){ //Cho theo bo dem thoi gian cua IP
	unsigned int start = aegis_read_timestamp(); //Thoi diem bat dau
	while(aegis_read_timestamp() - start<cycles){
	}
}

static unsigned int run_window(unsigned int interrupt_source,unsigned int *missed_control_count,unsigned int *elapsed_cycles){ //Cho ADC chay 50 ms, tra ve so vong lap ranh CPU lam duoc
	unsigned int idle_count = 0; //So vong lap ranh, cang nho thi CPU cang ban
	unsigned int first_millisecond; //Bo dem vong dieu khien luc bat dau
	unsigned int control_count; //So lan vong dieu khien da chay
	unsigned int stop_time; //Thoi diem tat ADC, chu ky clock
	alt_irq_context context; //Trang thai ngat truoc khi tat
	aegis_disable(AEGIS_CONTROL_ADC_ENABLE); //Tat ADC de dem mau tu dau
	wait_cycles(BENCHMARK_SETTLE_CYCLES);
	empty_fifo(); //Bo cac mau cu
	received_count = 0;
	active_interrupt = interrupt_source;
	aegis_clear_interrupts(AEGIS_INTERRUPT_NEW_AVERAGE|AEGIS_INTERRUPT_FIFO_HALF_FULL); //Xoa co cu
	aegis_enable_interrupts(interrupt_source);
	first_millisecond = control_get_milliseconds();
	context = alt_irq_disable_all(); //Doc thoi gian va bat ADC phai sat nhau
	start_time = aegis_read_timestamp();
	aegis_enable(AEGIS_CONTROL_ADC_ENABLE);
	alt_irq_enable_all(context);
	while(aegis_read_timestamp() - start_time<BENCHMARK_DURATION_CYCLES){ //CPU ranh thi dem, bi ngat thi dem duoc it hon
		idle_count = idle_count + 1;
	}
	context = alt_irq_disable_all(); //Doc thoi gian va tat ADC cung phai sat nhau
	stop_time = aegis_read_timestamp();
	aegis_disable(AEGIS_CONTROL_ADC_ENABLE);
	alt_irq_enable_all(context);
	control_count = control_get_milliseconds() - first_millisecond;
	wait_cycles(BENCHMARK_SETTLE_CYCLES); //Mau cuoi cung van duoc nhan
	aegis_enable_interrupts(0);
	*elapsed_cycles = stop_time - start_time;
	*missed_control_count = 0;
	if(control_count<*elapsed_cycles/AEGIS_CLOCK_CYCLES_PER_MILLISECOND){ //Vong dieu khien bi lo nhip
		*missed_control_count = *elapsed_cycles/AEGIS_CLOCK_CYCLES_PER_MILLISECOND - control_count;
	}
	return idle_count;
}

static unsigned int calculate_load(unsigned int baseline_count,unsigned int idle_count){ //Tai CPU so voi khi khong lay mau, phan nghin
	if(idle_count>=baseline_count){ //Chenh lech nho do sai so do
		return 0;
	}
	return (baseline_count - idle_count)*BENCHMARK_LOAD_SCALE/baseline_count;
}

void benchmark_run(unsigned int divider,benchmark_result *results){
	unsigned int baseline_count; //So vong lap ranh khi khong ai lay mau
	unsigned int idle_count; //So vong lap ranh cua cach dang do
	unsigned int elapsed_cycles; //Thoi gian do that su
	unsigned int missed_control_count; //So nhip dieu khien bi lo
	aegis_enable_interrupts(0); //Tam ngung ngat loi, mach phan cung van cat PWM neu co loi
	alt_ic_isr_register(DATA_ACQUISITION_CONTROLLER_IRQ_INTERRUPT_CONTROLLER_ID,DATA_ACQUISITION_CONTROLLER_IRQ,benchmark_interrupt,0,0); //Muon IRQ 0
	aegis_set_sample_divider(divider);
	aegis_configure_adc(CONTROL_CHANNEL,0); //So mu 0: khong lay trung binh, moi mau tho la 1 gia tri
	baseline_count = run_window(0,&missed_control_count,&elapsed_cycles); //Do moc: ADC chay nhung khong ai lay mau

	idle_count = run_window(AEGIS_INTERRUPT_NEW_AVERAGE,&missed_control_count,&elapsed_cycles); //Cach 1: CPU doc tung mau
	results[BENCHMARK_METHOD_CPU].expected_count = elapsed_cycles/divider;
	results[BENCHMARK_METHOD_CPU].received_count = received_count;
	results[BENCHMARK_METHOD_CPU].load = calculate_load(baseline_count,idle_count);
	results[BENCHMARK_METHOD_CPU].missed_control_count = missed_control_count;

	idle_count = run_window(AEGIS_INTERRUPT_FIFO_HALF_FULL,&missed_control_count,&elapsed_cycles); //Cach 2: CPU doc tung nua FIFO
	empty_fifo(); //Phan con lai chua du nua FIFO van la mau da nhan
	results[BENCHMARK_METHOD_FIFO].expected_count = elapsed_cycles/divider;
	results[BENCHMARK_METHOD_FIFO].received_count = received_count;
	results[BENCHMARK_METHOD_FIFO].load = calculate_load(baseline_count,idle_count);
	results[BENCHMARK_METHOD_FIFO].missed_control_count = missed_control_count;

	aegis_dma_stop();
	aegis_dma_start(SAMPLE_MEMORY_BASE,SAMPLE_MEMORY_SPAN/4);
	idle_count = run_window(0,&missed_control_count,&elapsed_cycles); //Cach 3: DMA tu ghi, CPU khong lam gi
	results[BENCHMARK_METHOD_DMA].expected_count = elapsed_cycles/divider/2*2; //DMA ghi tung cap 2 mau, mau le cuoi cung con cho cap
	results[BENCHMARK_METHOD_DMA].received_count = 2*aegis_dma_word_index();
	results[BENCHMARK_METHOD_DMA].load = calculate_load(baseline_count,idle_count);
	results[BENCHMARK_METHOD_DMA].missed_control_count = missed_control_count;
	aegis_dma_stop();

	aegis_set_sample_divider(AEGIS_DEFAULT_SAMPLE_DIVIDER); //Tra lai cau hinh binh thuong
	aegis_configure_adc(CONTROL_CHANNEL,AEGIS_DEFAULT_AVERAGE_EXPONENT);
	aegis_enable(AEGIS_CONTROL_ADC_ENABLE);
	fault_attach_interrupt(); //Tra IRQ 0 lai cho module loi
}
