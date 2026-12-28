`timescale 1ns/1ps
module tb_aegis_dma(); //Testbench cho DMA va doc hai kenh trong ca IP, gia lap Nios II va bo nho
    localparam CLOCK_PERIOD_NANOSECONDS = 20; //Chu ky clock 20 ns = 50 MHz
    localparam ADDRESS_CONTROL = 5'h00; //Dia chi thanh ghi theo register map
    localparam ADDRESS_ADC_CONFIG = 5'h01; //Kenh ADC, so mu trung binh, doc luan phien
    localparam ADDRESS_SAMPLE_DIVIDER = 5'h02; //Chu ky lay mau
    localparam ADDRESS_ADC_AVERAGE = 5'h05; //Gia tri trung binh moi nhat
    localparam ADDRESS_INTERRUPT_ENABLE = 5'h0C; //Cho phep ngat
    localparam ADDRESS_INTERRUPT_STATUS = 5'h0D; //Trang thai ngat
    localparam ADDRESS_DMA_CONTROL = 5'h18; //Bat tat DMA
    localparam ADDRESS_DMA_BASE_ADDRESS = 5'h19; //Dia chi dau vung nho
    localparam ADDRESS_DMA_LENGTH = 5'h1A; //Do dai vung nho
    localparam ADDRESS_DMA_WORD_INDEX = 5'h1B; //Vi tri DMA sap ghi
    localparam ADDRESS_DMA_LOST_COUNT = 5'h1C; //So mau DMA lam mat
    localparam DMA_BASE_ADDRESS = 32'h00020000; //Vung nho gia lap

    reg clock; //Clock 50 MHz
    reg reset_n; //Reset muc thap
    reg chip_select_n; //Avalon: chon IP, muc thap
    reg read_n; //Avalon: lenh doc, muc thap
    reg write_n; //Avalon: lenh ghi, muc thap
    reg [4:0] address; //Avalon: dia chi thanh ghi
    reg [31:0] write_data; //Avalon: du lieu ghi
    wire [31:0] read_data; //Avalon: du lieu doc
    wire interrupt; //Ngat tu IP
    wire adc_convst; //Chan CONVST noi giua IP va model
    wire adc_sck; //Chan SCK noi giua IP va model
    wire adc_sdi; //Chan SDI noi giua IP va model
    wire adc_sdo; //Chan SDO noi giua IP va model
    wire [3:0] pwm; //4 ngo ra PWM
    wire [31:0] master_address; //Dia chi DMA ghi
    wire master_write_n; //Lenh ghi cua DMA
    wire [31:0] master_write_data; //Du lieu DMA ghi
    reg master_wait_request; //Bus dang ban
    reg [31:0] memory [0:3]; //Bo nho gia lap 4 tu

    reg [31:0] read_value; //Gia tri vua doc tu IP
    integer pass_count; //So phep kiem tra dat
    integer fail_count; //So phep kiem tra sai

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
        .iMasterWaitRequest (master_wait_request) //Bus ban
    );

    ltc2308_model adc_model( //Model LTC2308, tra ve 1000 + 100 x kenh mV
        .iCONVST (adc_convst), //Tu IP
        .iSCK (adc_sck), //Tu IP
        .iSDI (adc_sdi), //Tu IP
        .oSDO (adc_sdo) //Ve IP
    );

    initial //Tao clock: dao trang thai moi 10 ns
    begin
        clock = 1'b0; //Bat dau o muc 0
        forever #(CLOCK_PERIOD_NANOSECONDS/2) clock = ~clock; //Dao lien tuc
    end

    always @(posedge clock) //Bo nho gia lap: bus ban 1 chu ky roi moi nhan du lieu
    begin
        master_wait_request <= master_write_n || ~master_wait_request; //Chu ky dau cua lenh ghi thi ban, chu ky sau thi nhan
        if (~master_write_n && ~master_wait_request) //Bus nhan du lieu
        begin
            memory[(master_address - DMA_BASE_ADDRESS)/4] <= master_write_data; //Ghi vao bo nho
        end
    end

    task check; //So sanh gia tri thuc te voi gia tri mong doi
        input [8*48-1:0] name; //Ten phep kiem tra, toi da 48 ky tu
        input integer actual; //Gia tri thuc te
        input integer expected; //Gia tri mong doi
        begin
            if (actual == expected) //Dung
            begin
                $display("PASS %0s: %0d", name, actual); //In ket qua dat
                pass_count = pass_count + 1; //Tang so lan dat
            end
            else //Sai
            begin
                $display("FAIL %0s: got %0d, expected %0d", name, actual, expected); //In ket qua sai
                fail_count = fail_count + 1; //Tang so lan sai
            end
        end
    endtask

    task avalon_write; //Gia lap Nios II ghi 1 thanh ghi, lenh ghi dai 1 chu ky
        input [4:0] address_value; //Dia chi can ghi
        input [31:0] data_value; //Du lieu can ghi
        begin
            @(negedge clock); //Doi tin hieu o canh xuong de khong dua voi canh len
            chip_select_n = 1'b0; //Chon IP
            write_n = 1'b0; //Bat dau lenh ghi
            address = address_value; //Dat dia chi
            write_data = data_value; //Dat du lieu
            @(negedge clock); //IP nhan lenh o canh len nam giua
            chip_select_n = 1'b1; //Bo chon IP
            write_n = 1'b1; //Ket thuc lenh ghi
        end
    endtask

    task avalon_read; //Gia lap Nios II doc 1 thanh ghi, lenh doc dai 2 chu ky (Read wait states = 1)
        input [4:0] address_value; //Dia chi can doc
        output [31:0] data_value; //Du lieu doc duoc
        begin
            @(negedge clock); //Doi tin hieu o canh xuong
            chip_select_n = 1'b0; //Chon IP
            read_n = 1'b0; //Bat dau lenh doc
            address = address_value; //Dat dia chi
            @(negedge clock); //Chu ky doc thu nhat: IP nap oReadData
            @(negedge clock); //Chu ky doc thu hai: IP thuc hien tac dung phu (xoa co, lay phan tu FIFO)
            data_value = read_data; //Lay du lieu giong Nios II
            chip_select_n = 1'b1; //Bo chon IP
            read_n = 1'b1; //Ket thuc lenh doc
        end
    endtask

    initial //Kich ban kiem tra
    begin
        pass_count = 0; //Chua co phep kiem tra nao
        fail_count = 0; //Chua co phep kiem tra nao
        reset_n = 1'b0; //Giu reset
        chip_select_n = 1'b1; //Avalon nghi
        read_n = 1'b1; //Khong doc
        write_n = 1'b1; //Khong ghi
        address = 5'd0; //Dia chi 0
        write_data = 32'd0; //Du lieu 0
        repeat (5) @(negedge clock); //Giu reset 5 chu ky
        reset_n = 1'b1; //Nha reset

        avalon_write(ADDRESS_ADC_CONFIG, 32'h23); //TC1: DMA ghi mau tho cua kenh 3 vao bo nho
        avalon_write(ADDRESS_SAMPLE_DIVIDER, 32'd300); //Lay mau moi 6 us
        avalon_write(ADDRESS_CONTROL, 32'h1); //Bat lay mau de bo ket qua dau tien
        repeat (1000) @(negedge clock); //Hon 3 lan do
        avalon_write(ADDRESS_CONTROL, 32'h0); //Tat lay mau truoc khi cai DMA
        avalon_write(ADDRESS_DMA_BASE_ADDRESS, DMA_BASE_ADDRESS); //Dia chi vung nho
        avalon_write(ADDRESS_DMA_LENGTH, 32'd4); //4 tu, chua 8 mau
        avalon_read(ADDRESS_DMA_BASE_ADDRESS, read_value); //Doc lai
        check("TC1 DMA_BASE_ADDRESS read back", read_value, DMA_BASE_ADDRESS); //Ghi gi doc nay
        avalon_write(ADDRESS_INTERRUPT_STATUS, 32'h1F); //Xoa het co ngat cu
        avalon_write(ADDRESS_INTERRUPT_ENABLE, 32'h18); //Chi cho phep 2 ngat cua DMA
        avalon_write(ADDRESS_DMA_CONTROL, 32'h1); //Bat DMA
        avalon_write(ADDRESS_CONTROL, 32'h1); //Bat lay mau ADC
        wait (interrupt == 1'b1); //Doi DMA ghi xong nua dau
        avalon_read(ADDRESS_INTERRUPT_STATUS, read_value); //Xem co ngat
        check("TC1 half interrupt", read_value[4:3], 1); //Chi co bit 3
        avalon_read(ADDRESS_DMA_WORD_INDEX, read_value); //Vi tri ghi
        check("TC1 DMA_WORD_INDEX after half", read_value, 2); //Da ghi 2 tu
        avalon_write(ADDRESS_INTERRUPT_STATUS, 32'h8); //Xoa bit 3
        check("TC1 interrupt low after clear", interrupt, 0); //Ngat ve 0
        wait (interrupt == 1'b1); //Doi DMA ghi xong nua sau
        avalon_read(ADDRESS_INTERRUPT_STATUS, read_value); //Xem co ngat
        check("TC1 full interrupt", read_value[4:3], 2); //Chi co bit 4
        avalon_write(ADDRESS_CONTROL, 32'h0); //Tat lay mau
        avalon_write(ADDRESS_DMA_CONTROL, 32'h0); //Tat DMA
        check("TC1 first word: two samples of channel 3", memory[0], 32'h35143514); //(3 << 12) + 1300, 2 lan
        check("TC1 last word: two samples of channel 3", memory[3], 32'h35143514); //(3 << 12) + 1300, 2 lan
        avalon_read(ADDRESS_DMA_LOST_COUNT, read_value); //So mau mat
        check("TC1 no sample lost", read_value, 0); //Khong mat mau nao

        avalon_write(ADDRESS_ADC_CONFIG, 32'h1A0); //TC2: doc luan phien kenh 0 va kenh 1, trung binh 4 mau
        repeat (10) @(negedge clock); //Doi cau hinh on dinh
        avalon_read(ADDRESS_ADC_CONFIG, read_value); //Doc lai
        check("TC2 ADC_CONFIG read back", read_value, 416); //0x1A0
        avalon_write(ADDRESS_CONTROL, 32'h1); //Bat lay mau de bo ket qua cu cua kenh 3
        repeat (1000) @(negedge clock); //Hon 3 lan do
        avalon_write(ADDRESS_INTERRUPT_STATUS, 32'h1F); //Xoa het co ngat cu
        avalon_write(ADDRESS_DMA_CONTROL, 32'h1); //Bat DMA
        wait (interrupt == 1'b1); //Doi nua dau
        avalon_write(ADDRESS_INTERRUPT_STATUS, 32'h8); //Xoa bit 3
        wait (interrupt == 1'b1); //Doi nua sau
        avalon_write(ADDRESS_DMA_CONTROL, 32'h0); //Tat DMA
        check("TC2 one sample per channel in each word", memory[3][14:12] + memory[3][30:28], 1); //Mot mau kenh 0, mot mau kenh 1
        check("TC2 sum of both samples", memory[3][11:0] + memory[3][27:16], 2100); //1000 cua kenh 0 cong 1100 cua kenh 1
        avalon_read(ADDRESS_ADC_AVERAGE, read_value); //Gia tri trung binh
        check("TC2 average uses channel 0 only", read_value, 1000); //Khong bi tron voi 1100 cua kenh 1

        $display(""); //Dong trong
        $display("aegis_dma: %0d PASS, %0d FAIL", pass_count, fail_count); //Tong ket
        $display(""); //Dong trong
        $stop; //Dung mo phong
    end

    initial //Bo chong treo: dung mo phong neu chay qua lau
    begin
        #3000000; //3 ms
        $display("TIMEOUT"); //Bao treo
        $stop; //Dung mo phong
    end
endmodule