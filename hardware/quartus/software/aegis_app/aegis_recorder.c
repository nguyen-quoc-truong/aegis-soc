#include "system.h" //SAMPLE_MEMORY_BASE, SAMPLE_MEMORY_SPAN
#include "io.h" //IORD_32DIRECT
#include "sys/alt_irq.h" //alt_irq_disable_all
#include "aegis_driver.h" //Driver IP AEGIS
#include "aegis_control.h" //control_get_milliseconds
#include "aegis_recorder.h" //Khai bao cua module nay

#define RECORDER_LENGTH_WORDS (SAMPLE_MEMORY_SPAN/4) //8192 tu, moi tu co 1 mau kenh 0 va 1 mau kenh duoc chon
#define RECORDER_SKIPPED_WORDS 8 //Bo vai tu dau de tranh cho DMA vua ghi de
#define RECORDER_SETTLE_MILLISECONDS 2 //Cho ket qua cua cau hinh cu ra het
#define RECORDER_TIMEOUT_MILLISECONDS 200 //Ghi day vung nho chi mat khoang 98 ms

static unsigned int first_word = 0; //Vi tri tu cu nhat duoc dung
static unsigned int recorded_channel = 0; //Kenh da ghi
static unsigned int lost_count = 0; //So mau mat trong lan ghi gan nhat

static void wait_milliseconds(unsigned int duration){ //Cho, vong dieu khien van chay trong ngat timer
	unsigned int start = control_get_milliseconds(); //Thoi diem bat dau
	while(control_get_milliseconds() - start<duration){
	}
}

int recorder_capture(unsigned int channel){
	unsigned int start; //Thoi diem bat DMA, ms
	unsigned int lost_before; //So mau mat truoc lan ghi nay
	unsigned int write_index; //Vi tri DMA dang ghi luc dung
	int result = 0; //0 la thanh cong
	alt_irq_context context; //Trang thai ngat truoc khi tat
	aegis_dma_stop(); //Chac chan DMA dang nghi
	aegis_set_sample_divider(RECORDER_SAMPLE_DIVIDER); //Lay mau nhanh hon vi chia cho 2 kenh
	aegis_configure_scan(channel,AEGIS_DEFAULT_AVERAGE_EXPONENT); //Kenh 0 van cap cho vong dieu khien
	wait_milliseconds(RECORDER_SETTLE_MILLISECONDS);
	lost_before = aegis_dma_lost_count();
	aegis_clear_interrupts(AEGIS_INTERRUPT_DMA_FULL); //Xoa co cu
	aegis_dma_start(SAMPLE_MEMORY_BASE,RECORDER_LENGTH_WORDS); //Tu day CPU khong phai doc tung mau
	start = control_get_milliseconds();
	while((aegis_read_interrupt_status()&AEGIS_INTERRUPT_DMA_FULL)==0){ //Cho DMA ghi het vung nho
		if(control_get_milliseconds() - start>=RECORDER_TIMEOUT_MILLISECONDS){
			result = -1; //DMA khong chay
			break;
		}
	}
	context = alt_irq_disable_all(); //Hai lenh sau phai sat nhau, khong de ngat chen vao
	write_index = aegis_dma_word_index(); //DMA da quay vong va ghi de tu 0 den vi tri nay
	aegis_dma_stop();
	alt_irq_enable_all(context);
	lost_count = aegis_dma_lost_count() - lost_before;
	first_word = write_index + RECORDER_SKIPPED_WORDS; //Du lieu cu nhat nam ngay sau vi tri DMA vua ghi
	recorded_channel = channel;
	aegis_set_sample_divider(AEGIS_DEFAULT_SAMPLE_DIVIDER); //Tra lai cau hinh binh thuong
	aegis_configure_adc(CONTROL_CHANNEL,AEGIS_DEFAULT_AVERAGE_EXPONENT);
	return result;
}

unsigned int recorder_get_sample(unsigned int index){
	unsigned int word_index = (first_word + index)%RECORDER_LENGTH_WORDS; //Vung nho vong tron
	unsigned int word = IORD_32DIRECT(SAMPLE_MEMORY_BASE,4*word_index); //1 tu gom 2 mau
	if(AEGIS_SAMPLE_CHANNEL(word)==recorded_channel){ //Mau can tim o 16 bit thap
		return AEGIS_SAMPLE_VALUE(word);
	}
	return AEGIS_SAMPLE_VALUE(word>>16); //Mau can tim o 16 bit cao
}

unsigned int recorder_get_lost_count(void){
	return lost_count;
}
