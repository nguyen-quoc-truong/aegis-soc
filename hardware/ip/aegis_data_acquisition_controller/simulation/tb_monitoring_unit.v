`timescale 1ns/1ps
module tb_monitoring_unit(); //Testbench ca IP: PI phan cung, qua dong, nhan ra am, dut day ADC, bo loc va DMA
    localparam CLOCK_PERIOD_NANOSECONDS = 20; //Chu ky clock 20 ns = 50 MHz
    localparam ADDRESS_CONTROL = 5'h00; //Dia chi thanh ghi theo register map
    localparam ADDRESS_ADC_CONFIG = 5'h01; //Cau hinh kenh
    localparam ADDRESS_SAMPLE_DIVIDER = 5'h02; //Chu ky lay mau
    localparam ADDRESS_STATUS = 5'h03; //Trang thai va nguon loi
    localparam ADDRESS_ADC_AVERAGE = 5'h05; //Dien ap trung binh
    localparam ADDRESS_MONITOR = 5'h0F; //Dong dien va bien do am
    localparam ADDRESS_DMA_CONTROL = 5'h18; //Bat tat DMA
    localparam ADDRESS_DMA_BASE_ADDRESS = 5'h19; //Dia chi dau vung nho
    localparam ADDRESS_DMA_LENGTH = 5'h1A; //Do dai vung nho
    localparam ADDRESS_PI_SETPOINT = 5'h1D; //Diem dat va gioi han dong
    localparam ADDRESS_PI_GAINS = 5'h1E; //He so PI
    localparam ADDRESS_TONE_CONFIG = 5'h1F; //Tan so va nguong am
    localparam CONTROL_BASE = 32'h27; //ADC, PWM, fail-safe va PI phan cung
    localparam CONTROL_TONE = 32'h40; //Bat nhan ra am
    localparam CONTROL_CURRENT = 32'h80; //Bat bao ve qua dong
    localparam CONTROL_FILTER = 32'h100; //Bat bo loc
    localparam CONTROL_CLEAR = 32'h10; //Xoa loi

    reg clock; //Clock 50 MHz
    reg reset_n; //Reset muc thap
    reg chip_select_n; //Avalon: chon IP
    reg read_n; //Avalon: lenh doc
    reg write_n; //Avalon: lenh ghi
    reg [4:0] address; //Avalon: dia chi
    reg [31:0] write_data; //Avalon: du lieu ghi
    wire [31:0] read_data; //Avalon: du lieu doc
    wire interrupt; //Ngat
    wire adc_convst; //Chan CONVST
    wire adc_sck; //Chan SCK
    wire adc_sdi; //Chan SDI
    wire adc_sdo; //Chan SDO
    wire [3:0] pwm; //4 ngo ra PWM
    wire [31:0] master_address; //Dia chi DMA ghi
    wire master_write_n; //Lenh ghi cua DMA
    wire [31:0] master_write_data; //Du lieu DMA ghi
    reg [31:0] memory [0:255]; //Bo nho gia lap 256 tu

    real voltage; //Dien ap tren tu cua mach RC, mV
    real highest_voltage; //Dien ap cao nhat tu luc xoa loi, mV
    reg wire_broken; //Bang 1: dut day ADC_IN0
    reg [11:0] motor_current; //Dien ap cam bien dong dien, mV
    integer tone_frequency; //Tan so am phat vao micro, Hz
    integer tone_amplitude; //Bien do am, mV
    wire [11:0] control_input = wire_broken ? 12'd0 : $rtoi(voltage); //ADC_IN0
    reg [11:0] microphone_input; //ADC_IN1
    reg [3:0] circuit_timer; //Tinh mach RC moi 10 chu ky clock cho nhanh

    reg [31:0] read_value; //Gia tri vua doc
    integer index; //Bien chay
    integer wrong_count; //So tu DMA sai thu tu kenh
    integer lowest; //Mau micro nho nhat trong bo nho
    integer highest; //Mau micro lon nhat trong bo nho
    integer motor_high_count; //So chu ky PWM dong co o muc cao
    integer pass_count; //So phep kiem tra dat
    integer fail_count; //So phep kiem tra sai

    defparam device_under_test.monitor.hardware_pi.UPDATE_CYCLES = 5000; //Rut ngan 10 lan de mo phong nhanh
    defparam device_under_test.monitor.hardware_pi.LOST_UPDATES = 40; //Rut ngan thoi gian bao dut day
    defparam device_under_test.monitor.microphone_tone.BLOCK_BITS = 8; //Khoi 256 mau thay vi 1024

    aegis_data_acquisition_controller device_under_test( //IP can kiem tra
        .iClock (clock), //Clock
        .iReset_n (reset_n), //Reset
        .iChipSelect_n (chip_select_n), //Avalon chip select
        .iRead_n (read_n), //Avalon read
        .iWrite_n (write_n), //Avalon write
        .iAddress (address), //Avalon address
        .iWriteData (write_data), //Avalon write data
        .oReadData (read_data), //Avalon read data
        .oInterrupt (interrupt), //Ngat
        .oADC_CONVST (adc_convst), //Ra model
        .oADC_SCK (adc_sck), //Ra model
        .oADC_SDI (adc_sdi), //Ra model
        .iADC_SDO (adc_sdo), //Tu model
        .oPwm (pwm), //4 kenh PWM
        .oMasterAddress (master_address), //Dia chi DMA ghi
        .oMasterWrite_n (master_write_n), //Lenh ghi cua DMA
        .oMasterWriteData (master_write_data), //Du lieu DMA ghi
        .iMasterWaitRequest (1'b0) //Bus luon ranh
    );

    signal_adc_model adc_model( //Model ADC nhan tin hieu thay doi theo thoi gian
        .iCONVST (adc_convst), //Tu IP
        .iSCK (adc_sck), //Tu IP
        .iSDI (adc_sdi), //Tu IP
        .iChannel0 (control_input), //Mach RC
        .iChannel1 (microphone_input), //Micro
        .iChannel2 (motor_current), //Cam bien dong dien
        .oSDO (adc_sdo) //Ve IP
    );

    initial //Tao clock
    begin
        clock = 1'b0; //Bat dau o muc 0
        forever #(CLOCK_PERIOD_NANOSECONDS/2) clock = ~clock; //Dao lien tuc
    end

    always @(posedge clock) //Mach RC va bo nho gia lap
    begin
        circuit_timer <= (circuit_timer == 4'd9) ? 4'd0 : circuit_timer + 4'd1; //Dem 0 den 9
        if (circuit_timer == 4'd9) //Moi 10 chu ky
        begin
            voltage <= voltage + ((pwm[0] ? 3300.0 : 0.0) - voltage)/5000.0; //Hang so thoi gian 1 ms, rut ngan 10 lan nhu PI
            if (voltage > highest_voltage) //Cao hon truoc
            begin
                highest_voltage <= voltage; //Luu lai de tinh vot lo
            end
        end
        if (pwm[1]) //PWM cua dong co
        begin
            motor_high_count <= motor_high_count + 1; //Dem muc cao
        end
        if (~master_write_n) //DMA ghi
        begin
            memory[master_address[9:2]] <= master_write_data; //Luu vao bo nho
        end
    end

    always @(negedge adc_convst) //Tinh san tin hieu micro cho lan do ke tiep, cach nhau deu dan
    begin
        microphone_input = $rtoi(1650.5 + tone_amplitude*$sin(6.283185307*tone_frequency*$realtime*0.000000001)); //Song sin quanh muc 1650 mV
    end

    task check; //So sanh gia tri thuc te voi khoang cho phep
        input [8*48-1:0] name; //Ten phep kiem tra
        input integer actual; //Gia tri thuc te
        input integer lowest_allowed; //Nho nhat cho phep
        input integer highest_allowed; //Lon nhat cho phep
        begin
            if (actual >= lowest_allowed && actual <= highest_allowed) //Trong khoang
            begin
                $display("PASS %0s: %0d", name, actual); //In ket qua dat
                pass_count = pass_count + 1; //Tang so lan dat
            end
            else //Ngoai khoang
            begin
                $display("FAIL %0s: got %0d, expected %0d to %0d", name, actual, lowest_allowed, highest_allowed); //In ket qua sai
                fail_count = fail_count + 1; //Tang so lan sai
            end
        end
    endtask

    task avalon_write; //Gia lap Nios II ghi 1 thanh ghi
        input [4:0] address_value; //Dia chi can ghi
        input [31:0] data_value; //Du lieu can ghi
        begin
            @(negedge clock); //Doi tin hieu o canh xuong
            chip_select_n = 1'b0; //Chon IP
            write_n = 1'b0; //Bat dau lenh ghi
            address = address_value; //Dat dia chi
            write_data = data_value; //Dat du lieu
            @(negedge clock); //IP nhan lenh o canh len nam giua
            chip_select_n = 1'b1; //Bo chon IP
            write_n = 1'b1; //Ket thuc lenh ghi
        end
    endtask

    task avalon_read; //Gia lap Nios II doc 1 thanh ghi
        input [4:0] address_value; //Dia chi can doc
        output [31:0] data_value; //Du lieu doc duoc
        begin
            @(negedge clock); //Doi tin hieu o canh xuong
            chip_select_n = 1'b0; //Chon IP
            read_n = 1'b0; //Bat dau lenh doc
            address = address_value; //Dat dia chi
            @(negedge clock); //Chu ky doc thu nhat
            @(negedge clock); //Chu ky doc thu hai
            data_value = read_data; //Lay du lieu
            chip_select_n = 1'b1; //Bo chon IP
            read_n = 1'b1; //Ket thuc lenh doc
        end
    endtask

    task clear_and_recover; //Xoa loi roi cho dien ap on dinh lai
        input [31:0] control_value; //Cac bit bat tat can giu
        begin
            highest_voltage = 0.0; //Do lai tu luc xoa loi
            avalon_write(ADDRESS_CONTROL, control_value | CONTROL_CLEAR); //Xoa loi
            repeat (400000) @(negedge clock); //8 ms, bang 80 lan cap nhat PI
        end
    endtask

    initial //Kich ban kiem tra
    begin
        pass_count = 0; //Chua co phep kiem tra nao
        fail_count = 0; //Chua co phep kiem tra nao
        voltage = 0.0; //Tu dien chua nap
        highest_voltage = 0.0; //Chua do
        circuit_timer = 4'd0; //Dem tu 0
        microphone_input = 12'd1650; //Im lang
        wire_broken = 1'b0; //Day con tot
        motor_current = 12'd2530; //Dong binh thuong
        tone_frequency = 2000; //Am can tim
        tone_amplitude = 0; //Im lang
        motor_high_count = 0; //Chua dem
        reset_n = 1'b0; //Giu reset
        chip_select_n = 1'b1; //Avalon nghi
        read_n = 1'b1; //Khong doc
        write_n = 1'b1; //Khong ghi
        address = 5'd0; //Dia chi 0
        write_data = 32'd0; //Du lieu 0
        repeat (5) @(negedge clock); //Giu reset 5 chu ky
        reset_n = 1'b1; //Nha reset

        avalon_write(ADDRESS_ADC_CONFIG, 32'h29A0); //TC1: kenh 0, 1, 2, 1, trung binh 4 mau
        avalon_write(ADDRESS_SAMPLE_DIVIDER, 32'd300); //Lay mau moi 6 us
        avalon_write(5'h10, 32'd1000); //Chu ky PWM kenh 0: 50 kHz
        avalon_write(5'h12, 32'd2500); //Chu ky PWM kenh 1 (dong co): 20 kHz
        avalon_write(5'h13, 32'd1250); //Dong co chay 50 phan tram
        avalon_write(ADDRESS_PI_SETPOINT, 32'h0A280672); //Gioi han dong 2600 mV, diem dat 1650 mV
        avalon_write(ADDRESS_PI_GAINS, 32'h001F0133); //Ki = 31, Kp = 307
        avalon_write(ADDRESS_TONE_CONFIG, 32'h00C87E8C); //Nguong 200 mV, he so 32396 ung voi 2000 Hz
        avalon_read(ADDRESS_ADC_CONFIG, read_value); //Doc lai
        check("TC1 ADC_CONFIG read back", read_value, 32'h29A0, 32'h29A0); //Ghi gi doc nay
        avalon_read(ADDRESS_PI_SETPOINT, read_value); //Doc lai
        check("TC1 PI_SETPOINT read back", read_value, 32'h0A280672, 32'h0A280672); //Ghi gi doc nay
        avalon_read(ADDRESS_PI_GAINS, read_value); //Doc lai
        check("TC1 PI_GAINS read back", read_value, 32'h001F0133, 32'h001F0133); //Ghi gi doc nay
        avalon_read(ADDRESS_TONE_CONFIG, read_value); //Doc lai
        check("TC1 TONE_CONFIG read back", read_value, 32'h00C87E8C, 32'h00C87E8C); //Ghi gi doc nay

        avalon_write(ADDRESS_CONTROL, CONTROL_BASE | CONTROL_TONE | CONTROL_CURRENT); //TC2: bat het, tu day Nios II khong lam gi, giong nhu bi treo
        repeat (400000) @(negedge clock); //8 ms khong co lenh Avalon nao
        check("TC2 voltage without the processor", $rtoi(voltage), 1630, 1670); //PI phan cung tu giu 1650 mV
        avalon_read(5'h11, read_value); //Duty dang dung
        check("TC2 PWM_DUTY_0 shows the hardware duty", read_value, 485, 515); //Khoang 500
        avalon_read(ADDRESS_MONITOR, read_value); //Hai gia tri giam sat
        check("TC2 motor current", read_value[27:16], 2530, 2530); //Dung kenh 2
        avalon_read(ADDRESS_STATUS, read_value); //Trang thai
        check("TC2 no fault", read_value[12:6], 0, 0); //Khong co loi nao

        avalon_write(ADDRESS_DMA_BASE_ADDRESS, 32'd0); //TC3: DMA ghi 256 tu
        avalon_write(ADDRESS_DMA_LENGTH, 32'd256); //Vung nho 256 tu
        avalon_write(ADDRESS_DMA_CONTROL, 32'd1); //Bat DMA
        repeat (170000) @(negedge clock); //Du de ghi day (256 x 600 chu ky)
        avalon_write(ADDRESS_DMA_CONTROL, 32'd0); //Tat DMA
        wrong_count = 0; //Dem lai
        for (index = 1; index < 256; index = index + 1) //Moi tu phai co dung 1 mau micro, mau con lai luan phien kenh 0 va 2
        begin
            if ((memory[index][14:12] == 3'd1) == (memory[index][30:28] == 3'd1)) //Khong co hoac co ca hai
            begin
                wrong_count = wrong_count + 1; //Sai
            end
            if (memory[index][14:12] + memory[index][30:28] + memory[index-1][14:12] + memory[index-1][30:28] != 4) //0 + 1 + 2 + 1
            begin
                wrong_count = wrong_count + 1; //Sai
            end
        end
        check("TC3 words with a wrong channel order", wrong_count, 0, 0); //Thu tu 0, 1, 2, 1

        motor_current = 12'd2700; //TC4: dong co bi ket, dong tang vot
        repeat (30000) @(negedge clock); //0,6 ms
        avalon_read(ADDRESS_STATUS, read_value); //Trang thai
        check("TC4 over-current fault source", read_value[12:6], 7'b1000001, 7'b1000001); //Bit 12 va bit FAULT
        motor_high_count = 0; //Dem lai
        repeat (10000) @(negedge clock); //4 chu ky PWM dong co
        check("TC4 motor PWM is off", motor_high_count, 0, 0); //Da cat
        motor_current = 12'd2530; //Dong ve binh thuong
        clear_and_recover(CONTROL_BASE | CONTROL_TONE | CONTROL_CURRENT); //Xoa loi
        check("TC4 voltage recovers", $rtoi(voltage), 1630, 1670); //Chay lai binh thuong

        tone_frequency = 3000; //TC5: am khac, to
        tone_amplitude = 800; //800 mV
        repeat (800000) @(negedge clock); //Du hon 4 khoi
        avalon_read(ADDRESS_STATUS, read_value); //Trang thai
        check("TC5 other tone ignored", read_value[12:6], 0, 0); //Khong bao loi
        tone_frequency = 2000; //Dung am can tim
        tone_amplitude = 500; //500 mV
        repeat (800000) @(negedge clock); //Du hon 4 khoi
        avalon_read(ADDRESS_STATUS, read_value); //Trang thai
        check("TC5 tone fault source", read_value[12:6], 7'b0100001, 7'b0100001); //Bit 11 va bit FAULT
        avalon_read(ADDRESS_MONITOR, read_value); //Bien do am
        check("TC5 tone level", read_value[15:0], 450, 550); //Khoang 500 mV
        tone_amplitude = 0; //Tat am
        repeat (160000) @(negedge clock); //Cho khoi do cuoi qua het
        clear_and_recover(CONTROL_BASE | CONTROL_CURRENT); //Xoa loi, tat nhan ra am
        check("TC5 no overshoot after a long fault", $rtoi(highest_voltage), 1630, 1750); //Tich phan phai duoc xoa trong luc loi

        wire_broken = 1'b1; //TC6: dut day ADC_IN0
        repeat (400000) @(negedge clock); //80 lan cap nhat, qua 40 lan bao hoa
        avalon_read(ADDRESS_STATUS, read_value); //Trang thai
        check("TC6 broken wire fault source", read_value[12:6], 7'b0010001, 7'b0010001); //Bit 10 va bit FAULT
        check("TC6 voltage falls to zero", $rtoi(voltage), 0, 800); //PWM kenh 0 da cat
        wire_broken = 1'b0; //Noi lai day
        clear_and_recover(CONTROL_BASE); //Xoa loi
        check("TC6 voltage recovers", $rtoi(voltage), 1630, 1670); //Chay lai binh thuong

        tone_frequency = 15000; //TC7: nhieu tan so cao vao micro
        tone_amplitude = 1000; //1000 mV
        avalon_write(ADDRESS_CONTROL, CONTROL_BASE | CONTROL_FILTER); //Bat bo loc
        repeat (60000) @(negedge clock); //Cho bo loc on dinh
        avalon_write(ADDRESS_DMA_CONTROL, 32'd1); //Bat DMA
        repeat (170000) @(negedge clock); //Ghi day vung nho
        avalon_write(ADDRESS_DMA_CONTROL, 32'd0); //Tat DMA
        lowest = 4095; //Bat dau do
        highest = 0; //Bat dau do
        wrong_count = 0; //Dem lai
        for (index = 0; index < 256; index = index + 1) //Tim mau micro trong moi tu
        begin
            read_value = (memory[index][14:12] == 3'd1) ? memory[index][11:0] : memory[index][27:16]; //Mau micro
            if ((memory[index][14:12] == 3'd1) == (memory[index][30:28] == 3'd1)) //Moi tu van phai co dung 1 mau micro
            begin
                wrong_count = wrong_count + 1; //Sai
            end
            if (read_value < lowest) //Nho hon
            begin
                lowest = read_value; //Luu lai
            end
            if (read_value > highest) //Lon hon
            begin
                highest = read_value; //Luu lai
            end
        end
        check("TC7 channel order kept with the filter", wrong_count, 0, 0); //Bo loc khong lam lech thu tu
        check("TC7 lowest filtered sample", lowest, 1640, 1652); //Nhieu 15 kHz bi chan
        check("TC7 highest filtered sample", highest, 1648, 1660); //Chi con muc 1650 mV

        $display(""); //Dong trong
        $display("monitoring_unit: %0d PASS, %0d FAIL", pass_count, fail_count); //Tong ket
        $display(""); //Dong trong
        $stop; //Dung mo phong
    end
endmodule

module signal_adc_model( //Model LTC2308 rut gon, tin hieu vao thay doi theo thoi gian
    input iCONVST, //Bat dau chuyen doi
    input iSCK, //Clock SPI
    input iSDI, //Cau hinh kenh
    input [11:0] iChannel0, //Dien ap kenh 0, mV
    input [11:0] iChannel1, //Dien ap kenh 1, mV
    input [11:0] iChannel2, //Dien ap kenh 2, mV
    output oSDO //Du lieu ra
);
    reg [5:0] configuration; //Cau hinh dang nhan
    reg [2:0] bit_count; //So bit da nhan
    reg [2:0] channel; //Kenh dang chuyen doi
    reg [11:0] shift_register; //Du lieu dang gui

    assign oSDO = shift_register[11]; //Bit cao ra truoc
    initial //Trang thai dau
    begin
        configuration = 6'b100010; //Kenh 0
        bit_count = 3'd0; //Chua nhan bit nao
        channel = 3'd0; //Kenh 0
        shift_register = 12'd0; //Chua co du lieu
    end
    always @(posedge iCONVST) //Giu mau cua kenh da chon o frame truoc
    begin
        channel = {configuration[3], configuration[2], configuration[4]}; //Giai ma S1, S0, O/S
        shift_register = (channel == 3'd0) ? iChannel0 : (channel == 3'd1) ? iChannel1 : iChannel2; //Lay mau
        bit_count = 3'd0; //San sang nhan cau hinh moi
    end
    always @(posedge iSCK) //Nhan 6 bit cau hinh
    begin
        if (bit_count < 3'd6) //Con thieu bit
        begin
            configuration = {configuration[4:0], iSDI}; //Dich vao
            bit_count = bit_count + 3'd1; //Them 1 bit
        end
    end
    always @(negedge iSCK) //Gui bit ke tiep
    begin
        shift_register = {shift_register[10:0], 1'b0}; //Dich ra
    end
endmodule
