#include "system.h" //SAMPLE_MEMORY_BASE
#include "io.h" //IORD_16DIRECT, IORD_32DIRECT
#include "aegis_driver.h" //Driver IP AEGIS
#include "aegis_control.h" //CONTROL_CHANNEL
#include "aegis_stream.h" //Khai bao cua module nay

#define STREAM_SETTLE_CYCLES 5000 //Cho 100 us de ket qua cua cau hinh cu ra het
#define STREAM_AMPLITUDE_MINIMUM 100 //Dao dong nho hon 100 mV coi nhu khong co tin hieu
#define STREAM_LEVEL_DISABLED 4096 //Lon hon moi gia tri ADC nen khong bao gio vuot qua

static unsigned int stream_channel = 0; //Kenh dang xu ly
static unsigned int current_half = 0; //0: dang cho nua dau, 1: dang cho nua sau
static unsigned int processed_samples = 0; //Tong so mau da xu ly
static unsigned int signal_is_high = 0; //1 khi tin hieu dang o tren muc giua
static unsigned int high_level = STREAM_LEVEL_DISABLED; //Muc tinh la da len, mV
static unsigned int low_level = 0; //Muc tinh la da xuong, mV
static unsigned int crossing_count = 0; //Tong so lan di len
static unsigned int crossing_position = 0; //Vi tri lan di len gan nhat
static unsigned int overrun_count = 0; //So lan bi ghi de
static unsigned int lost_before = 0; //So mau mat truoc khi bat dau

static unsigned int half_flag(unsigned int half){ //Co ngat bao nua nay da ghi xong
	if(half==0){
		return AEGIS_INTERRUPT_DMA_HALF;
	}
	return AEGIS_INTERRUPT_DMA_FULL;
}

void stream_start(unsigned int channel){
	unsigned int start; //Thoi diem bat dau cho, chu ky clock
	aegis_dma_stop(); //Chac chan DMA dang nghi
	aegis_set_sample_divider(STREAM_SAMPLE_DIVIDER);
	aegis_configure_scan(channel,AEGIS_DEFAULT_AVERAGE_EXPONENT); //Kenh 0 van cap cho vong dieu khien
	start = aegis_read_timestamp();
	while(aegis_read_timestamp() - start<STREAM_SETTLE_CYCLES){
	}
	stream_channel = channel;
	current_half = 0; //DMA luon bat dau tu nua dau
	processed_samples = 0;
	signal_is_high = 0;
	high_level = STREAM_LEVEL_DISABLED; //Nua dau tien chi dung de do muc giua
	low_level = 0;
	crossing_count = 0;
	crossing_position = 0;
	overrun_count = 0;
	lost_before = aegis_dma_lost_count();
	aegis_clear_interrupts(AEGIS_INTERRUPT_DMA_HALF|AEGIS_INTERRUPT_DMA_FULL); //Xoa co cu
	aegis_dma_start(SAMPLE_MEMORY_BASE,STREAM_LENGTH_WORDS);
}

int stream_block_is_ready(void){
	return (aegis_read_interrupt_status()&half_flag(current_half))!=0;
}

void stream_process_block(stream_block *block){
	unsigned int start = aegis_read_timestamp(); //De do thoi gian CPU ban
	unsigned int offset = current_half*STREAM_BLOCK_SAMPLES*4; //Dia chi byte cua nua can xu ly
	unsigned int minimum = AEGIS_ADC_MAXIMUM; //Gia tri nho nhat dang tim
	unsigned int maximum = 0; //Gia tri lon nhat dang tim
	unsigned int sum = 0; //Tong de tinh trung binh, toi da 4096 x 4095 nen khong tran
	unsigned int middle; //Muc giua cua tin hieu
	unsigned int margin; //Khoang chong nhieu quanh muc giua
	unsigned int index; //Bien chay
	unsigned int value; //Mau dang xet
	aegis_clear_interrupts(half_flag(current_half)); //Xoa co cua nua nay
	if(AEGIS_SAMPLE_CHANNEL(IORD_32DIRECT(SAMPLE_MEMORY_BASE,offset))!=stream_channel){ //Mau can tim o 16 bit cao cua tu
		offset = offset + 2;
	}
	for(index = 0; index<STREAM_BLOCK_SAMPLES; index++){
		value = AEGIS_SAMPLE_VALUE(IORD_16DIRECT(SAMPLE_MEMORY_BASE,offset)); //Chi doc 16 bit cua kenh nay
		offset = offset + 4; //Sang tu ke tiep
		sum = sum + value;
		if(value<minimum){
			minimum = value;
		}
		if(value>maximum){
			maximum = value;
		}
		if(signal_is_high){
			if(value<low_level){ //Da xuong han
				signal_is_high = 0;
			}
		}
		else if(value>high_level){ //Vua di len qua muc giua
			signal_is_high = 1;
			crossing_count = crossing_count + 1;
			crossing_position = processed_samples + index;
		}
	}
	processed_samples = processed_samples + STREAM_BLOCK_SAMPLES;
	middle = (minimum + maximum)/2; //Muc giua dung cho nua ke tiep
	margin = (maximum - minimum)/8;
	if(maximum - minimum<STREAM_AMPLITUDE_MINIMUM){ //Khong co tin hieu, khong dem
		high_level = STREAM_LEVEL_DISABLED;
	}
	else{
		high_level = middle + margin;
	}
	low_level = middle - margin;
	current_half = 1 - current_half; //Lan sau cho nua kia
	if(stream_block_is_ready()){ //DMA da ghi xong nua kia, tuc la dang ghi de len nua vua xu ly
		overrun_count = overrun_count + 1;
	}
	block->minimum = minimum;
	block->maximum = maximum;
	block->mean = sum/STREAM_BLOCK_SAMPLES;
	block->crossing_count = crossing_count;
	block->crossing_position = crossing_position;
	block->busy_cycles = aegis_read_timestamp() - start;
}

void stream_stop(void){
	aegis_dma_stop();
	aegis_set_sample_divider(AEGIS_DEFAULT_SAMPLE_DIVIDER);
	aegis_configure_adc(CONTROL_CHANNEL,AEGIS_DEFAULT_AVERAGE_EXPONENT);
}

unsigned int stream_get_overrun_count(void){
	return overrun_count;
}

unsigned int stream_get_lost_count(void){
	return aegis_dma_lost_count() - lost_before;
}
