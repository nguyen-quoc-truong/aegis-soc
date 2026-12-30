module aegis_top( //Top-level cua project, noi he thong Nios II ra chan board DE10-Standard
    input CLOCK_50, //Clock 50 MHz tren board
    input [3:0] KEY, //4 nut nhan, nhan thi bang 0
    input [9:0] SW, //10 cong tac gat
    output [9:0] LEDR, //10 LED do
    output [6:0] HEX0, //LED 7 doan so 0, doan sang khi bang 0
    output [6:0] HEX1, //LED 7 doan so 1
    output [6:0] HEX2, //LED 7 doan so 2
    output [6:0] HEX3, //LED 7 doan so 3
    output [6:0] HEX4, //LED 7 doan so 4
    output [6:0] HEX5, //LED 7 doan so 5
    output ADC_CONVST, //Chan CONVST cua LTC2308
    output ADC_SCLK, //Chan SCK cua LTC2308
    output ADC_DIN, //Chan SDI cua LTC2308, du lieu cau hinh vao ADC
    input ADC_DOUT, //Chan SDO cua LTC2308, ket qua tu ADC ra
    output DRAM_CLK, //Clock cua SDRAM, som hon clock he thong 3 ns
    output DRAM_CKE, //Cho phep clock cua SDRAM
    output [12:0] DRAM_ADDR, //Dia chi hang va cot
    output [1:0] DRAM_BA, //Chon 1 trong 4 bank
    inout [15:0] DRAM_DQ, //Du lieu 16 bit
    output DRAM_LDQM, //Che byte thap
    output DRAM_UDQM, //Che byte cao
    output DRAM_CS_N, //Chon chip, muc thap
    output DRAM_WE_N, //Lenh ghi, muc thap
    output DRAM_CAS_N, //Lenh cot, muc thap
    output DRAM_RAS_N, //Lenh hang, muc thap
    inout [6:0] GPIO //GPIO[3:0] la 4 kenh PWM, GPIO[4] la SCL, GPIO[5] la SDA cua I2C, GPIO[6] la nut nhan MKE-M02
);
    wire i2c_clock_output_enable; //Bang 1 thi keo SCL xuong 0
    wire i2c_data_output_enable; //Bang 1 thi keo SDA xuong 0
    wire system_clock; //Clock 50 MHz cho ca he thong, lay tu PLL
    wire pll_locked; //Bang 1 khi clock tu PLL da on dinh
    assign GPIO[4] = i2c_clock_output_enable ? 1'b0 : 1'bz; //Open-drain: chi keo xuong 0, muc 1 do dien tro keo len tao ra
    assign GPIO[5] = i2c_data_output_enable ? 1'b0 : 1'bz; //Open-drain cho SDA
    wire [3:0] pwm_output; //4 kenh PWM tu IP
    wire motor_key_n; //Nut MKE-M02 da loc rung, nhan thi bang 0
    assign GPIO[0] = pwm_output[0]; //PWM cho mach RC
    assign GPIO[3:2] = pwm_output[3:2]; //2 kenh con lai
    assign GPIO[6] = 1'bz; //Chi doc, khong lai ra
    motor_button motor_button_instance( //Nut nhan bat tat dong co
        .iClock (system_clock), //Clock 50 MHz tu PLL
        .iReset_n (KEY[0] && pll_locked), //Cung reset voi he thong
        .iButton (GPIO[6]), //Tin hieu tu nut MKE-M02
        .iPwm (pwm_output[1]), //PWM dong co tu IP
        .oPwm (GPIO[1]), //PWM dong co ra L298N
        .oKey_n (motor_key_n) //Bao cho Nios II
    );
    system_pll system_pll_instance( //Tao 2 clock 50 MHz lech pha nhau cho he thong va SDRAM
        .refclk (CLOCK_50), //Clock tren board
        .rst (1'b0), //Khong reset PLL
        .outclk_0 (system_clock), //50 MHz, lech pha 0
        .outclk_1 (DRAM_CLK), //50 MHz, som hon 3 ns
        .locked (pll_locked) //Clock da on dinh
    );
    aegis_system aegis_system_instance( //He thong Nios II tao boi Platform Designer
        .clock_clk (system_clock), //Clock 50 MHz tu PLL
        .reset_reset_n (KEY[0] && pll_locked), //KEY0 la nut reset, giu reset khi clock chua on dinh
        .led_export (LEDR), //LED do
        .switch_export (SW), //Cong tac gat
        .key_export ({motor_key_n, KEY[3:1]}), //Bit 3 la nut MKE-M02, bit 2 den 0 la KEY3 den KEY1
        .hex_low_export ({HEX3, HEX2, HEX1, HEX0}), //28 bit: HEX0 o bit 6:0, HEX3 o bit 27:21
        .hex_high_export ({HEX5, HEX4}), //14 bit: HEX4 o bit 6:0, HEX5 o bit 13:7
        .adc_convst (ADC_CONVST), //Ra chan CONVST
        .adc_sck (ADC_SCLK), //Ra chan SCK
        .adc_sdi (ADC_DIN), //Ra chan SDI
        .adc_sdo (ADC_DOUT), //Vao tu chan SDO
        .sdram_addr (DRAM_ADDR), //Dia chi SDRAM
        .sdram_ba (DRAM_BA), //Bank
        .sdram_cas_n (DRAM_CAS_N), //Lenh cot
        .sdram_cke (DRAM_CKE), //Cho phep clock
        .sdram_cs_n (DRAM_CS_N), //Chon chip
        .sdram_dq (DRAM_DQ), //Du lieu
        .sdram_dqm ({DRAM_UDQM, DRAM_LDQM}), //Bit 1 byte cao, bit 0 byte thap
        .sdram_ras_n (DRAM_RAS_N), //Lenh hang
        .sdram_we_n (DRAM_WE_N), //Lenh ghi
        .i2c_scl_in (GPIO[4]), //Doc muc that tren SCL
        .i2c_sda_in (GPIO[5]), //Doc muc that tren SDA, gom ca bit ACK tu OLED
        .i2c_scl_oe (i2c_clock_output_enable), //IP yeu cau keo SCL xuong
        .i2c_sda_oe (i2c_data_output_enable), //IP yeu cau keo SDA xuong
        .pwm_pwm (pwm_output) //4 kenh PWM
    );
endmodule
