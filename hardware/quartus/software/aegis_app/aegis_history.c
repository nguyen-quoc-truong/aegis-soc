#include "system.h" //SDRAM_BASE, SDRAM_SPAN
#include "io.h" //IORD_32DIRECT, IOWR_32DIRECT
#include "sys/alt_irq.h" //alt_irq_disable_all
#include "aegis_driver.h" //Driver IP AEGIS
#include "aegis_control.h" //control_get_milliseconds
#include "aegis_monitoring.h" //MONITORING_MICROPHONE_CHANNEL
#include "aegis_history.h" //Khai bao cua module nay

#define HISTORY_LENGTH_WORDS (SDRAM_SPAN/4 - 8192) //16 769 024 tu, thanh ghi do dai cua DMA chi co 24 bit
#define HISTORY_WORD_CYCLES 600 //Moi tu gom 2 mau, moi mau 300 chu ky clock
#define HISTORY_SAMPLE_PERIOD 12000 //Micro co 1 mau trong moi tu: 12 us
#define HISTORY_AFTER_FAULT_MILLISECONDS 1000 //Ghi them 1 giay sau loi
#define HISTORY_WORDS_FROM_MILLISECONDS(milliseconds) ((milliseconds)*250/3) //1 ms co 83,33 tu
#define HISTORY_TEST_STEP 1024 //Thu 1 tu trong moi 1 KB
#define HISTORY_TEST_PATTERN 0xA5A5A5A5 //Mau bit de thu

static int active = 0; //1 khi dang ghi
static int wrapped = 0; //1 khi da ghi het vong, toan bo vung nho deu co du lieu
static int fault_seen = 0; //1 khi da thay loi trong luc ghi
static unsigned int fault_seen_time = 0; //Luc thay loi, ms
static unsigned int fault_time = 0; //Luc loi theo dong ho cua IP, chu ky clock
static unsigned int end_word = 0; //Vi tri ngay sau tu moi nhat
static unsigned int available_words = 0; //So tu con giu duoc
static unsigned int lost_before = 0; //So mau mat truoc lan ghi nay
static history_summary last_summary; //Tong ket cua lan ghi gan nhat
static unsigned int replay_channel = 0; //Kenh dang xem lai
static unsigned int replay_word = 0; //Tu chua mau ke tiep
static unsigned int replay_stride = 0; //So tu giua 2 mau
static unsigned int replay_period = 0; //Khoang cach giua 2 mau, ns

static unsigned int add_words(unsigned int position,unsigned int count){ //Cong vi tri trong vung nho vong tron
	position = position + count;
	if(position>=HISTORY_LENGTH_WORDS){
		position = position - HISTORY_LENGTH_WORDS;
	}
	return position;
}

static int word_has_channel(unsigned int word,unsigned int channel){ //Tu nay co mau cua kenh can tim khong
	return AEGIS_SAMPLE_CHANNEL(word)==channel || AEGIS_SAMPLE_CHANNEL(word>>16)==channel;
}

static unsigned int read_word(unsigned int position){
	return IORD_32DIRECT(SDRAM_BASE,4*position);
}

unsigned int history_test_memory(unsigned int *tested_count){
	unsigned int errors = 0; //So tu sai
	unsigned int count = 0; //So tu da thu
	unsigned int offset; //Dia chi byte trong SDRAM
	unsigned int bit; //Duong du lieu dang thu
	for(bit = 0; bit<32; bit++){ //Thu tung duong du lieu
		IOWR_32DIRECT(SDRAM_BASE,0,1u<<bit);
		IOWR_32DIRECT(SDRAM_BASE,4,~(1u<<bit)); //Ghi o khac de du lieu cu khong con nam tren bus
		if(IORD_32DIRECT(SDRAM_BASE,0)!=1u<<bit){
			errors = errors + 1;
		}
		count = count + 1;
	}
	for(offset = 4; offset<SDRAM_SPAN; offset = offset*2){ //Thu tung duong dia chi: moi o ghi 1 gia tri rieng
		IOWR_32DIRECT(SDRAM_BASE,offset,offset);
	}
	IOWR_32DIRECT(SDRAM_BASE,0,0);
	for(offset = 4; offset<SDRAM_SPAN; offset = offset*2){
		if(IORD_32DIRECT(SDRAM_BASE,offset)!=offset){ //Duong dia chi bi ho hoac chap thi 2 o trung nhau
			errors = errors + 1;
		}
		count = count + 1;
	}
	for(offset = 0; offset<SDRAM_SPAN; offset = offset + HISTORY_TEST_STEP){ //Ghi rai deu ca 64 MB
		IOWR_32DIRECT(SDRAM_BASE,offset,offset^HISTORY_TEST_PATTERN);
	}
	for(offset = 0; offset<SDRAM_SPAN; offset = offset + HISTORY_TEST_STEP){ //Doc lai sau khi da ghi het, thu ca viec lam tuoi
		if(IORD_32DIRECT(SDRAM_BASE,offset)!=(offset^HISTORY_TEST_PATTERN)){
			errors = errors + 1;
		}
		count = count + 1;
	}
	available_words = 0; //Du lieu cu da bi ghi de
	*tested_count = count;
	return errors;
}

void history_start(void){
	aegis_dma_stop(); //Chac chan DMA dang nghi
	wrapped = 0;
	fault_seen = 0;
	available_words = 0;
	lost_before = aegis_dma_lost_count();
	aegis_clear_interrupts(AEGIS_INTERRUPT_DMA_HALF|AEGIS_INTERRUPT_DMA_FULL); //Co FULL bat len nghia la da het 1 vong
	aegis_dma_start(SDRAM_BASE,HISTORY_LENGTH_WORDS); //Tu day CPU khong phai lam gi
	active = 1;
}

void history_stop(void){
	unsigned int now; //Thoi diem dung, chu ky clock
	alt_irq_context context; //Trang thai ngat truoc khi tat
	if(active==0){
		return;
	}
	context = alt_irq_disable_all(); //Ba lenh sau phai sat nhau
	end_word = aegis_dma_word_index();
	now = aegis_read_timestamp();
	aegis_dma_stop();
	alt_irq_enable_all(context);
	if(aegis_read_interrupt_status()&AEGIS_INTERRUPT_DMA_FULL){
		wrapped = 1;
	}
	available_words = end_word;
	if(wrapped){
		available_words = HISTORY_LENGTH_WORDS;
	}
	active = 0;
	last_summary.duration = available_words/250*3; //Moi tu 12 us
	last_summary.fault_offset = 0;
	if(fault_seen){
		last_summary.fault_offset = (now - fault_time)/AEGIS_CLOCK_CYCLES_PER_MILLISECOND;
	}
	last_summary.lost_count = aegis_dma_lost_count() - lost_before;
}

int history_is_active(void){
	return active;
}

int history_poll(void){
	aegis_fault_log log; //Thong tin loi do IP chot lai
	if(active==0){
		return 0;
	}
	if(fault_seen==0 && aegis_is_fault()){ //Loi dau tien trong luc ghi
		aegis_read_fault_log(&log);
		fault_seen = 1;
		fault_time = log.time;
		fault_seen_time = control_get_milliseconds();
	}
	if(fault_seen && control_get_milliseconds() - fault_seen_time>=HISTORY_AFTER_FAULT_MILLISECONDS){ //Da co du lieu truoc va sau loi
		history_stop();
		return 1;
	}
	return 0;
}

void history_get_summary(history_summary *summary){
	*summary = last_summary;
}

int history_select(unsigned int channel,unsigned int milliseconds,unsigned int step){
	unsigned int distance = HISTORY_WORDS_FROM_MILLISECONDS(milliseconds); //So tu tinh tu diem cuoi
	unsigned int count; //So mau lay duoc
	if(active || distance==0 || distance>available_words){ //Chua dung ghi hoac khong con du lieu xa toi do
		return -1;
	}
	replay_channel = channel;
	replay_word = add_words(end_word,HISTORY_LENGTH_WORDS - distance);
	replay_stride = step;
	if(channel!=MONITORING_MICROPHONE_CHANNEL){ //Kenh 0 va kenh 2 thay phien nhau, cach 1 tu moi co
		replay_stride = 2*step;
		if(word_has_channel(read_word(replay_word),channel)==0){
			replay_word = add_words(replay_word,1);
			distance = distance - 1;
		}
	}
	replay_period = replay_stride*HISTORY_SAMPLE_PERIOD;
	count = distance/replay_stride;
	if(count>HISTORY_SAMPLE_COUNT){
		count = HISTORY_SAMPLE_COUNT;
	}
	count = count/16*16; //Moi dong RAW co 16 mau
	if(count==0){
		return -1;
	}
	return count;
}

unsigned int history_get_sample(void){
	unsigned int word = read_word(replay_word); //1 tu gom 2 mau
	replay_word = add_words(replay_word,replay_stride);
	if(AEGIS_SAMPLE_CHANNEL(word)==replay_channel){ //Mau can tim o 16 bit thap
		return AEGIS_SAMPLE_VALUE(word);
	}
	return AEGIS_SAMPLE_VALUE(word>>16); //Mau can tim o 16 bit cao
}

unsigned int history_get_period(void){
	return replay_period;
}
