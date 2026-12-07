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
    inout [5:0] GPIO //GPIO[3:0] la 4 kenh PWM, GPIO[4] la SCL, GPIO[5] la SDA cua I2C
);
    wire i2c_clock_output_enable; //Bang 1 thi keo SCL xuong 0
    wire i2c_data_output_enable; //Bang 1 thi keo SDA xuong 0
    assign GPIO[4] = i2c_clock_output_enable ? 1'b0 : 1'bz; //Open-drain: chi keo xuong 0, muc 1 do dien tro keo len tao ra
    assign GPIO[5] = i2c_data_output_enable ? 1'b0 : 1'bz; //Open-drain cho SDA
    aegis_system aegis_system_instance( //He thong Nios II tao boi Platform Designer
        .clock_clk (CLOCK_50), //Clock 50 MHz
        .reset_reset_n (KEY[0]), //KEY0 la nut reset
        .led_export (LEDR), //LED do
        .switch_export (SW), //Cong tac gat
        .key_export (KEY[3:1]), //KEY3 den KEY1 cho firmware
        .hex_low_export ({HEX3, HEX2, HEX1, HEX0}), //28 bit: HEX0 o bit 6:0, HEX3 o bit 27:21
        .hex_high_export ({HEX5, HEX4}), //14 bit: HEX4 o bit 6:0, HEX5 o bit 13:7
        .adc_convst (ADC_CONVST), //Ra chan CONVST
        .adc_sck (ADC_SCLK), //Ra chan SCK
        .adc_sdi (ADC_DIN), //Ra chan SDI
        .adc_sdo (ADC_DOUT), //Vao tu chan SDO
        .i2c_scl_in (GPIO[4]), //Doc muc that tren SCL
        .i2c_sda_in (GPIO[5]), //Doc muc that tren SDA, gom ca bit ACK tu OLED
        .i2c_scl_oe (i2c_clock_output_enable), //IP yeu cau keo SCL xuong
        .i2c_sda_oe (i2c_data_output_enable), //IP yeu cau keo SDA xuong
        .pwm_pwm (GPIO[3:0]) //4 kenh PWM
    );
endmodule
