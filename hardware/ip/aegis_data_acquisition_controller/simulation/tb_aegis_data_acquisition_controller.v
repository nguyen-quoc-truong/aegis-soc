`timescale 1ns/1ps
module tb_aegis_data_acquisition_controller(); //Testbench tu kiem tra cho top-level, gia lap Nios II doc ghi qua Avalon
    localparam CLOCK_PERIOD_NANOSECONDS = 20; //Chu ky clock 20 ns = 50 MHz
    localparam ADDRESS_CONTROL = 5'h00; //Dia chi thanh ghi theo register map
    localparam ADDRESS_ADC_CONFIG = 5'h01; //Kenh ADC va so mu trung binh
    localparam ADDRESS_SAMPLE_DIVIDER = 5'h02; //Chu ky lay mau
    localparam ADDRESS_STATUS = 5'h03; //Cac co trang thai
    localparam ADDRESS_ADC_RAW_SAMPLE = 5'h04; //Mau tho moi nhat
    localparam ADDRESS_ADC_AVERAGE = 5'h05; //Gia tri trung binh moi nhat
    localparam ADDRESS_FIFO_DATA = 5'h06; //Cong doc FIFO
    localparam ADDRESS_FIFO_COUNT = 5'h07; //So phan tu trong FIFO
    localparam ADDRESS_THRESHOLD_HIGH = 5'h08; //Nguong tren
    localparam ADDRESS_THRESHOLD_LOW = 5'h09; //Nguong duoi
    localparam ADDRESS_INTERRUPT_ENABLE = 5'h0C; //Cho phep ngat
    localparam ADDRESS_INTERRUPT_STATUS = 5'h0D; //Trang thai ngat
    localparam ADDRESS_TIMESTAMP = 5'h0E; //Bo dem thoi gian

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

    reg [31:0] read_value; //Gia tri vua doc tu IP
    reg [31:0] first_timestamp; //Gia tri TIMESTAMP lan doc thu nhat
    integer pass_count; //So phep kiem tra dat
    integer fail_count; //So phep kiem tra sai
    integer all_channel_cycles; //So chu ky ca 4 kenh PWM deu bang 1
    integer any_channel_cycles; //So chu ky co it nhat 1 kenh PWM bang 1
    integer channel; //Bien chay cho 4 kenh PWM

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
        .oPwm (pwm) //4 kenh PWM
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

    task count_pwm_active; //Dem so chu ky PWM bang 1 trong 200 chu ky
        output integer all_cycles; //So chu ky ca 4 kenh deu bang 1
        output integer any_cycles; //So chu ky co it nhat 1 kenh bang 1
        integer cycle; //Bien chay
        begin
            all_cycles = 0; //Bat dau dem tu 0
            any_cycles = 0; //Bat dau dem tu 0
            for (cycle=0; cycle<200; cycle=cycle + 1) //Quan sat 200 chu ky = 2 chu ky PWM
            begin
                @(negedge clock); //Lay mau o canh xuong
                if (pwm == 4'b1111) //Ca 4 kenh deu bang 1
                begin
                    all_cycles = all_cycles + 1; //Dem them
                end
                if (pwm != 4'b0000) //Co it nhat 1 kenh bang 1
                begin
                    any_cycles = any_cycles + 1; //Dem them
                end
            end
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

        avalon_read(ADDRESS_CONTROL, read_value); //TC1: gia tri reset theo register map
        check("TC1 reset CONTROL", read_value, 0); //Tat het
        avalon_read(ADDRESS_ADC_CONFIG, read_value); //Kenh 0, so mu 4
        check("TC1 reset ADC_CONFIG", read_value, 64); //0x40
        avalon_read(ADDRESS_SAMPLE_DIVIDER, read_value); //100 000 mau moi giay
        check("TC1 reset SAMPLE_DIVIDER", read_value, 500); //500 chu ky
        avalon_read(ADDRESS_STATUS, read_value); //Chi co FIFO_EMPTY bang 1
        check("TC1 reset STATUS", read_value, 8); //Bit 3
        avalon_read(ADDRESS_THRESHOLD_HIGH, read_value); //Nguong tren lon nhat
        check("TC1 reset THRESHOLD_HIGH", read_value, 4095); //0xFFF
        avalon_read(ADDRESS_THRESHOLD_LOW, read_value); //Tat nguong duoi
        check("TC1 reset THRESHOLD_LOW", read_value, 0); //0
        avalon_read(ADDRESS_FIFO_COUNT, read_value); //FIFO rong
        check("TC1 reset FIFO_COUNT", read_value, 0); //0
        avalon_read(ADDRESS_INTERRUPT_ENABLE, read_value); //Tat ngat
        check("TC1 reset INTERRUPT_ENABLE", read_value, 0); //0

        avalon_write(5'h16, 32'd1000); //TC2: thanh ghi doc ghi, PWM_PERIOD_3
        avalon_read(5'h16, read_value); //Doc lai
        check("TC2 PWM_PERIOD_3 read back", read_value, 1000); //Ghi gi doc nay
        avalon_write(5'h15, 32'd250); //PWM_DUTY_2
        avalon_read(5'h15, read_value); //Doc lai
        check("TC2 PWM_DUTY_2 read back", read_value, 250); //Ghi gi doc nay
        avalon_write(ADDRESS_THRESHOLD_LOW, 32'h123); //Nguong duoi 291
        avalon_read(ADDRESS_THRESHOLD_LOW, read_value); //Doc lai
        check("TC2 THRESHOLD_LOW read back", read_value, 291); //0x123
        avalon_write(ADDRESS_THRESHOLD_LOW, 32'd0); //Tat lai nguong duoi de khong gay loi o cac phan sau
        avalon_write(ADDRESS_STATUS, 32'hFFFF); //Ghi vao thanh ghi chi doc
        avalon_read(ADDRESS_STATUS, read_value); //Phai khong doi
        check("TC2 STATUS ignores write", read_value, 8); //Van chi co FIFO_EMPTY
        avalon_read(5'h0F, read_value); //Dia chi du tru
        check("TC2 reserved address reads 0", read_value, 0); //Doc ra 0

        avalon_read(ADDRESS_TIMESTAMP, first_timestamp); //TC3: bo dem thoi gian phai tang
        avalon_read(ADDRESS_TIMESTAMP, read_value); //Doc lan hai
        check("TC3 TIMESTAMP increases", read_value > first_timestamp, 1); //Lan sau lon hon lan truoc

        avalon_write(ADDRESS_ADC_CONFIG, 32'h23); //TC4: kenh 3, trung binh 2^2 = 4 mau
        avalon_write(ADDRESS_SAMPLE_DIVIDER, 32'd300); //Lay mau moi 6 us cho mo phong nhanh
        avalon_write(ADDRESS_INTERRUPT_ENABLE, 32'h1); //Chi cho phep ngat NEW_AVERAGE
        avalon_write(ADDRESS_CONTROL, 32'h1); //Bat lay mau ADC
        wait (interrupt == 1'b1); //Doi gia tri trung binh dau tien
        check("TC4 interrupt on new average", interrupt, 1); //Ngat len 1
        avalon_read(ADDRESS_INTERRUPT_STATUS, read_value); //Xem co ngat
        check("TC4 INTERRUPT_STATUS bit 0 set", read_value[0], 1); //Co NEW_AVERAGE
        avalon_write(ADDRESS_INTERRUPT_STATUS, 32'h1); //Ghi 1 vao bit 0 de xoa
        avalon_read(ADDRESS_INTERRUPT_STATUS, read_value); //Doc lai
        check("TC4 INTERRUPT_STATUS cleared by write 1", read_value[0], 0); //Da xoa
        check("TC4 interrupt low after clear", interrupt, 0); //Ngat ve 0

                read_value = 32'd0; //Chuan bi vong doi
        while (read_value < 2) //Doi den khi FIFO co 2 gia tri trung binh
        begin
            avalon_read(ADDRESS_FIFO_COUNT, read_value); //Hoi so phan tu
        end
        avalon_write(ADDRESS_CONTROL, 32'h0); //Tat lay mau de so lieu dung yen
        repeat (200) @(negedge clock); //Doi lan chuyen doi dang do (neu co) chay xong

        avalon_read(ADDRESS_STATUS, read_value); //TC5: doc ADC_AVERAGE phai xoa co NEW_AVERAGE
        check("TC5 NEW_AVERAGE set", read_value[2], 1); //Co gia tri trung binh chua doc
        avalon_read(ADDRESS_ADC_AVERAGE, read_value); //Doc gia tri trung binh
        check("TC5 ADC_AVERAGE channel 3 = 1300 mV", read_value, 1300); //1000 + 100 x 3
        avalon_read(ADDRESS_STATUS, read_value); //Doc lai trang thai
        check("TC5 NEW_AVERAGE cleared by read", read_value[2], 0); //Co da bi xoa

        avalon_read(ADDRESS_ADC_RAW_SAMPLE, read_value); //TC6: mau tho co kem kenh
        check("TC6 ADC_RAW_SAMPLE channel 3, 1300", read_value, 13588); //(3 << 12) + 1300

        avalon_read(ADDRESS_FIFO_COUNT, read_value); //TC7: moi lan doc FIFO_DATA lay ra dung 1 phan tu
        check("TC7 FIFO_COUNT before read", read_value, 2); //2 gia tri trung binh
        avalon_read(ADDRESS_FIFO_DATA, read_value); //Phan tu cu nhat
        check("TC7 FIFO first entry (channel 3, 1225)", read_value, 13513); //Mau dau con la kenh 0 do do tre cua LTC2308
        avalon_read(ADDRESS_FIFO_COUNT, read_value); //Chi giam 1
        check("TC7 FIFO_COUNT after first read", read_value, 1); //Con 1
        avalon_read(ADDRESS_FIFO_DATA, read_value); //Phan tu thu hai
        check("TC7 FIFO second entry (channel 3, 1300)", read_value, 13588); //(3 << 12) + 1300
        avalon_read(ADDRESS_STATUS, read_value); //FIFO phai rong
        check("TC7 FIFO_EMPTY after two reads", read_value[3], 1); //Bit 3
        avalon_read(ADDRESS_FIFO_DATA, read_value); //Doc khi rong
        check("TC7 FIFO_DATA reads 0 when empty", read_value, 0); //Doc ra 0

        for (channel=0; channel<4; channel=channel + 1) //TC8: 4 kenh PWM chu ky 100, do rong 50
        begin
            avalon_write(5'h10 + 2*channel, 32'd100); //PWM_PERIOD_n
            avalon_write(5'h11 + 2*channel, 32'd50); //PWM_DUTY_n
        end
        avalon_write(ADDRESS_INTERRUPT_ENABLE, 32'h4); //Chi cho phep ngat FAULT
        avalon_write(ADDRESS_CONTROL, 32'h6); //Bat PWM va fail-safe
        count_pwm_active(all_channel_cycles, any_channel_cycles); //Quan sat PWM
        check("TC8 all four PWM running before fault", all_channel_cycles > 0, 1); //Ca 4 kenh co xung
        check("TC8 interrupt low before fault", interrupt, 0); //Chua co loi
        avalon_write(ADDRESS_CONTROL, 32'hE); //Ghi them bit 3: tao loi phan mem
        avalon_read(ADDRESS_STATUS, read_value); //Xem co loi
        check("TC8 STATUS FAULT", read_value[6], 1); //Bit 6
        check("TC8 STATUS FAULT_SOFTWARE", read_value[9], 1); //Bit 9
        avalon_read(ADDRESS_CONTROL, read_value); //Bit 3 tu xoa
        check("TC8 CONTROL bit 3 self-clears", read_value, 6); //Chi con bit 1 va bit 2
        count_pwm_active(all_channel_cycles, any_channel_cycles); //Quan sat PWM khi co loi
        check("TC8 PWM forced off during fault", any_channel_cycles, 0); //Khong kenh nao co xung
        avalon_read(ADDRESS_INTERRUPT_STATUS, read_value); //Xem co ngat
        check("TC8 INTERRUPT_STATUS bit 2 set", read_value[2], 1); //Co FAULT
        check("TC8 interrupt high on fault", interrupt, 1); //Ngat len 1
        avalon_write(ADDRESS_CONTROL, 32'h16); //Ghi bit 4: xoa loi, giu PWM va fail-safe
        avalon_read(ADDRESS_STATUS, read_value); //Xem co loi
        check("TC8 STATUS FAULT cleared", read_value[6], 0); //Da xoa
        count_pwm_active(all_channel_cycles, any_channel_cycles); //Quan sat PWM sau khi xoa loi
        check("TC8 PWM resumes after clear", all_channel_cycles > 0, 1); //PWM chay lai

        $display(""); //Dong trong
        $display("aegis_data_acquisition_controller: %0d PASS, %0d FAIL", pass_count, fail_count); //Tong ket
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