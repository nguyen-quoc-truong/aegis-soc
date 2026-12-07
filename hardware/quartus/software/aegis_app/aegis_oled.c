#include "system.h" //I2C_MASTER_NAME
#include "altera_avalon_i2c.h" //Driver HAL cua Avalon I2C
#include "aegis_oled.h" //Khai bao cua module nay

#define OLED_CONTROL_COMMAND 0x00 //Byte dieu khien: cac byte sau la lenh
#define OLED_CONTROL_DATA 0x40 //Byte dieu khien: cac byte sau la diem anh
#define FONT_FIRST_CHARACTER ' ' //Ky tu dau tien trong bang font
#define FONT_LAST_CHARACTER 'Z' //Ky tu cuoi cung trong bang font
#define FONT_COLUMN_COUNT 5 //Moi ky tu rong 5 cot

static ALT_AVALON_I2C_DEV_t *i2c_device = 0; //Thiet bi I2C, bang 0 khi chua tim thay man hinh

static const unsigned char font[FONT_LAST_CHARACTER - FONT_FIRST_CHARACTER + 1][FONT_COLUMN_COUNT] = { //Font 5x7, moi byte la 1 cot, bit 0 o tren cung
	{0x00,0x00,0x00,0x00,0x00}, //Dau cach
	{0x00,0x00,0x5F,0x00,0x00}, //!
	{0x00,0x07,0x00,0x07,0x00}, //"
	{0x14,0x7F,0x14,0x7F,0x14}, //#
	{0x24,0x2A,0x7F,0x2A,0x12}, //$
	{0x23,0x13,0x08,0x64,0x62}, //%
	{0x36,0x49,0x55,0x22,0x50}, //&
	{0x00,0x05,0x03,0x00,0x00}, //Dau nhay don
	{0x00,0x1C,0x22,0x41,0x00}, //(
	{0x00,0x41,0x22,0x1C,0x00}, //)
	{0x08,0x2A,0x1C,0x2A,0x08}, //*
	{0x08,0x08,0x3E,0x08,0x08}, //+
	{0x00,0x50,0x30,0x00,0x00}, //Dau phay
	{0x08,0x08,0x08,0x08,0x08}, //-
	{0x00,0x60,0x60,0x00,0x00}, //.
	{0x20,0x10,0x08,0x04,0x02}, ///
	{0x3E,0x51,0x49,0x45,0x3E}, //0
	{0x00,0x42,0x7F,0x40,0x00}, //1
	{0x42,0x61,0x51,0x49,0x46}, //2
	{0x21,0x41,0x45,0x4B,0x31}, //3
	{0x18,0x14,0x12,0x7F,0x10}, //4
	{0x27,0x45,0x45,0x45,0x39}, //5
	{0x3C,0x4A,0x49,0x49,0x30}, //6
	{0x01,0x71,0x09,0x05,0x03}, //7
	{0x36,0x49,0x49,0x49,0x36}, //8
	{0x06,0x49,0x49,0x29,0x1E}, //9
	{0x00,0x36,0x36,0x00,0x00}, //:
	{0x00,0x56,0x36,0x00,0x00}, //;
	{0x00,0x08,0x14,0x22,0x41}, //<
	{0x14,0x14,0x14,0x14,0x14}, //=
	{0x41,0x22,0x14,0x08,0x00}, //>
	{0x02,0x01,0x51,0x09,0x06}, //?
	{0x32,0x49,0x79,0x41,0x3E}, //@
	{0x7E,0x11,0x11,0x11,0x7E}, //A
	{0x7F,0x49,0x49,0x49,0x36}, //B
	{0x3E,0x41,0x41,0x41,0x22}, //C
	{0x7F,0x41,0x41,0x22,0x1C}, //D
	{0x7F,0x49,0x49,0x49,0x41}, //E
	{0x7F,0x09,0x09,0x01,0x01}, //F
	{0x3E,0x41,0x41,0x51,0x32}, //G
	{0x7F,0x08,0x08,0x08,0x7F}, //H
	{0x00,0x41,0x7F,0x41,0x00}, //I
	{0x20,0x40,0x41,0x3F,0x01}, //J
	{0x7F,0x08,0x14,0x22,0x41}, //K
	{0x7F,0x40,0x40,0x40,0x40}, //L
	{0x7F,0x02,0x04,0x02,0x7F}, //M
	{0x7F,0x04,0x08,0x10,0x7F}, //N
	{0x3E,0x41,0x41,0x41,0x3E}, //O
	{0x7F,0x09,0x09,0x09,0x06}, //P
	{0x3E,0x41,0x51,0x21,0x5E}, //Q
	{0x7F,0x09,0x19,0x29,0x46}, //R
	{0x46,0x49,0x49,0x49,0x31}, //S
	{0x01,0x01,0x7F,0x01,0x01}, //T
	{0x3F,0x40,0x40,0x40,0x3F}, //U
	{0x1F,0x20,0x40,0x20,0x1F}, //V
	{0x7F,0x20,0x18,0x20,0x7F}, //W
	{0x63,0x14,0x08,0x14,0x63}, //X
	{0x07,0x08,0x70,0x08,0x07}, //Y
	{0x61,0x51,0x49,0x45,0x43} //Z
};

static const unsigned char initialization_commands[] = { //Chuoi lenh khoi tao, chay duoc tren ca SSD1306 va SSD1315
	0xAE, //Tat man hinh trong luc cau hinh
	0xD5,0x80, //Tan so dao dong noi
	0xA8,0x3F, //64 dong
	0xD3,0x00, //Khong dich dong
	0x40, //Dong bat dau la dong 0
	0x8D,0x14, //Bat bo bom dien tich, tao dien ap cao cho OLED tu nguon 3.3 V
	0x20,0x00, //Che do dia chi ngang: ghi het 1 dong tu dong sang dong tiep theo
	0xA1, //Lat trai phai cho dung chieu
	0xC8, //Lat tren duoi cho dung chieu
	0xDA,0x12, //Cach noi chan COM cua man hinh 128x64
	0x81,0xCF, //Do tuong phan
	0xD9,0xF1, //Thoi gian nap truoc
	0xDB,0x40, //Muc dien ap VCOMH
	0xA4, //Hien thi theo bo nho
	0xA6, //Hien thi thuong, khong dao mau
	0x2E, //Tat cuon man hinh
	0xAF //Bat man hinh
};

static int send_bytes(unsigned char control,const unsigned char *bytes,unsigned int count){ //Gui byte dieu khien cong count byte trong 1 lan truyen I2C
	unsigned char buffer[1 + OLED_WIDTH]; //Byte dieu khien cong toi da 128 byte
	unsigned int index; //Bien chay
	if(i2c_device==0 || count>OLED_WIDTH){ //Chua co man hinh hoac qua dai
		return -1;
	}
	buffer[0] = control; //Byte dau tien cho man hinh biet la lenh hay diem anh
	for(index = 0; index<count; index++){
		buffer[index + 1] = bytes[index];
	}
	if(alt_avalon_i2c_master_tx(i2c_device,buffer,count + 1,ALT_AVALON_I2C_NO_INTERRUPTS)!=ALT_AVALON_I2C_SUCCESS){ //Khong co ACK hoac loi bus
		return -1;
	}
	return 0;
}

static void set_position(unsigned int page,unsigned int column_pixel){ //Dat vung ghi: tu cot column_pixel den het dong, trong 1 trang
	unsigned char commands[6]; //2 lenh, moi lenh 3 byte
	commands[0] = 0x21; //Lenh dat khoang cot
	commands[1] = column_pixel; //Cot bat dau
	commands[2] = OLED_WIDTH - 1; //Cot ket thuc
	commands[3] = 0x22; //Lenh dat khoang trang
	commands[4] = page; //Trang bat dau
	commands[5] = page; //Trang ket thuc
	send_bytes(OLED_CONTROL_COMMAND,commands,6);
}

int oled_initialize(void){
	ALT_AVALON_I2C_MASTER_CONFIG_t configuration; //Cau hinh toc do I2C
	unsigned char display_off = 0xAE; //Lenh tat man hinh, dung de do dia chi
	i2c_device = alt_avalon_i2c_open(I2C_MASTER_NAME); //Mo thiet bi "/dev/i2c_master"
	if(i2c_device==0){ //BSP khong co I2C
		return -1;
	}
	alt_avalon_i2c_master_config_get(i2c_device,&configuration); //Doc cau hinh mac dinh
	alt_avalon_i2c_master_config_speed_set(i2c_device,&configuration,OLED_I2C_SPEED); //Dat toc do 100 kHz
	alt_avalon_i2c_master_config_set(i2c_device,&configuration); //Ghi cau hinh vao IP
	alt_avalon_i2c_master_target_set(i2c_device,OLED_ADDRESS_PRIMARY); //Thu dia chi 0x3C
	if(send_bytes(OLED_CONTROL_COMMAND,&display_off,1)!=0){ //Khong co ACK o 0x3C
		alt_avalon_i2c_master_target_set(i2c_device,OLED_ADDRESS_SECONDARY); //Thu dia chi 0x3D
		if(send_bytes(OLED_CONTROL_COMMAND,&display_off,1)!=0){ //Khong co man hinh
			i2c_device = 0; //Danh dau khong co man hinh, cac ham khac se bo qua
			return -1;
		}
	}
	send_bytes(OLED_CONTROL_COMMAND,initialization_commands,sizeof(initialization_commands)); //Gui chuoi khoi tao
	oled_clear(); //Bo nho man hinh luc bat nguon co gia tri ngau nhien
	return 0;
}

void oled_clear(void){
	unsigned char zeros[OLED_WIDTH] = {0}; //128 byte 0 la 1 trang toi
	unsigned int page; //Bien chay
	for(page = 0; page<OLED_PAGE_COUNT; page++){
		set_position(page,0);
		send_bytes(OLED_CONTROL_DATA,zeros,OLED_WIDTH);
	}
}

void oled_print(unsigned int row,unsigned int column,const char *text){
	unsigned char pixels[OLED_COLUMN_COUNT*OLED_CHARACTER_WIDTH]; //Diem anh cua ca dong, toi da 126 byte
	unsigned int count = 0; //So byte diem anh da dien
	unsigned int index; //Bien chay
	char character; //Ky tu dang xu ly
	if(row>=OLED_PAGE_COUNT || column>=OLED_COLUMN_COUNT){ //Ngoai man hinh
		return;
	}
	while(*text!='\0' && column + count/OLED_CHARACTER_WIDTH<OLED_COLUMN_COUNT){ //Dung khi het chuoi hoac het dong
		character = *text;
		if(character>='a' && character<='z'){ //Font chi co chu hoa
			character = character - 'a' + 'A';
		}
		if(character<FONT_FIRST_CHARACTER || character>FONT_LAST_CHARACTER){ //Ky tu khong co trong font
			character = '?';
		}
		for(index = 0; index<FONT_COLUMN_COUNT; index++){ //Chep 5 cot cua ky tu
			pixels[count] = font[character - FONT_FIRST_CHARACTER][index];
			count = count + 1;
		}
		pixels[count] = 0x00; //Cot trong giua 2 ky tu
		count = count + 1;
		text = text + 1; //Sang ky tu tiep theo
	}
	set_position(row,column*OLED_CHARACTER_WIDTH); //Cot ky tu doi sang cot diem anh
	send_bytes(OLED_CONTROL_DATA,pixels,count);
}

void oled_print_number(unsigned int row,unsigned int column,unsigned int value,unsigned int width){
	char text[11]; //Toi da 10 chu so cong ky tu ket thuc
	int position; //Vi tri dang dien, tu phai sang trai
	if(width>10){
		width = 10;
	}
	text[width] = '\0'; //Ket thuc chuoi
	for(position = width - 1; position>=0; position--){
		if(value>0 || position==(int)width - 1){ //Con chu so, hoac la hang don vi cua so 0
			text[position] = '0' + value%10;
			value = value/10;
		}
		else{
			text[position] = ' '; //Dau cach phia truoc de xoa so cu dai hon
		}
	}
	oled_print(row,column,text);
}
