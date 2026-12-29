`timescale 1ns/1ps
module tb_aegis_spectrum_analyzer(); //Testbench cho IP phan tich pho: dung tan so, dung bien do, bo muc mot chieu
    localparam CLOCK_PERIOD_NANOSECONDS = 20; //50 MHz
    localparam SAMPLE_COUNT = 1024; //So mau cua 1 lan tinh
    localparam ADDRESS_CONTROL = 11'h400; //Bat dau va trang thai
    localparam ADDRESS_CYCLE_COUNT = 11'h401; //Thoi gian tinh
    localparam real PI = 3.14159265358979; //So pi

    reg clock; //Clock
    reg reset_n; //Reset muc thap
    reg chip_select_n; //Avalon: chon IP
    reg read_n; //Avalon: lenh doc
    reg write_n; //Avalon: lenh ghi
    reg [10:0] address; //Avalon: dia chi
    reg [31:0] write_data; //Avalon: du lieu ghi
    wire [31:0] read_data; //Avalon: du lieu doc

    reg [31:0] read_value; //Gia tri vua doc
    reg [11:0] sample; //Mau dang ghi, de xem dang song
    integer amplitude [0:511]; //Bien do doc duoc, mV nhan 16
    integer spectrum_value; //Bien do dang doc, de xem dang song
    integer index; //Bien chay
    integer peak_index; //Tan so lon nhat
    integer second_index; //Tan so lon thu hai, cach dinh thu nhat tren 2 o
    integer largest_other; //Bien do lon nhat ngoai vung dinh
    integer pass_count; //So phep kiem tra dat
    integer fail_count; //So phep kiem tra sai

    aegis_spectrum_analyzer device_under_test( //IP can kiem tra
        .iClock (clock), //Clock
        .iReset_n (reset_n), //Reset
        .iChipSelect_n (chip_select_n), //Avalon chip select
        .iRead_n (read_n), //Avalon read
        .iWrite_n (write_n), //Avalon write
        .iAddress (address), //Avalon address
        .iWriteData (write_data), //Avalon write data
        .oReadData (read_data) //Avalon read data
    );

    initial //Tao clock
    begin
        clock = 1'b0; //Bat dau o muc 0
        forever #(CLOCK_PERIOD_NANOSECONDS/2) clock = ~clock; //Dao lien tuc
    end

    task check; //So sanh gia tri thuc te voi khoang cho phep
        input [8*56-1:0] name; //Ten phep kiem tra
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

    task avalon_write; //Gia lap Nios II ghi 1 o
        input [10:0] address_value; //Dia chi can ghi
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

    task avalon_read; //Gia lap Nios II doc 1 o, lenh doc dai 2 chu ky
        input [10:0] address_value; //Dia chi can doc
        output [31:0] data_value; //Du lieu doc duoc
        begin
            @(negedge clock); //Doi tin hieu o canh xuong
            chip_select_n = 1'b0; //Chon IP
            read_n = 1'b0; //Bat dau lenh doc
            address = address_value; //Dat dia chi
            @(posedge clock); //Chu ky doc thu nhat
            @(posedge clock); //Chu ky doc thu hai: Nios II lay du lieu o canh nay
            data_value = read_data; //Du lieu ngay truoc canh len
            @(negedge clock);
            chip_select_n = 1'b1; //Bo chon IP
            read_n = 1'b1; //Ket thuc lenh doc
        end
    endtask

    task load_two_tones; //Ghi 1024 mau: 2 song sin cong voi muc mot chieu
        input real first_bin; //Tan so thu nhat, tinh theo o tan so
        input integer first_amplitude; //Bien do thu nhat, mV
        input real second_bin; //Tan so thu hai
        input integer second_amplitude; //Bien do thu hai, mV
        input integer level; //Muc mot chieu, mV
        begin
            for (index = 0; index < SAMPLE_COUNT; index = index + 1) //Tung mau
            begin
                sample = $rtoi(level + first_amplitude*$sin(2.0*PI*first_bin*index/SAMPLE_COUNT) + second_amplitude*$sin(2.0*PI*second_bin*index/SAMPLE_COUNT) + 0.5); //Lam tron
                avalon_write(index, sample); //Ghi vao IP
            end
        end
    endtask

    task run_transform; //Bat dau, cho xong, doc 512 bien do, tim 2 dinh
        begin
            avalon_write(ADDRESS_CONTROL, 32'd1); //Bat dau
            read_value = 32'd1; //Coi nhu dang tinh
            while (read_value[0]) //Cho het ban
            begin
                avalon_read(ADDRESS_CONTROL, read_value);
            end
            peak_index = 1; //Bo o 0 vi la muc mot chieu
            for (index = 0; index < 512; index = index + 1) //Doc het
            begin
                avalon_read(index, read_value);
                amplitude[index] = read_value; //Luu lai
                spectrum_value = read_value; //De xem dang song
                if (index > 0 && amplitude[index] > amplitude[peak_index]) //Dinh moi
                begin
                    peak_index = index;
                end
            end
            second_index = (peak_index > 10) ? 1 : 500; //Bat dau tim o xa dinh thu nhat
            for (index = 1; index < 512; index = index + 1) //Tim dinh thu hai
            begin
                if ((index > peak_index + 2 || index < peak_index - 2) && amplitude[index] > amplitude[second_index])
                begin
                    second_index = index;
                end
            end
            largest_other = amplitude[second_index]; //Bien do lon nhat ngoai vung dinh thu nhat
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
        address = 11'd0; //Dia chi 0
        write_data = 32'd0; //Du lieu 0
        sample = 12'd0; //Chua co mau
        spectrum_value = 0; //Chua co ket qua
        repeat (5) @(negedge clock); //Giu reset 5 chu ky
        reset_n = 1'b1; //Nha reset

        load_two_tones(0.0, 0, 0.0, 0, 1650); //TC1: chi co muc mot chieu
        run_transform;
        check("TC1 constant input: every amplitude is zero", amplitude[peak_index] + amplitude[0], 0, 0);

        load_two_tones(12.0, 500, 0.0, 0, 1650); //TC2: 1 song sin 500 mV o dung o 12 (977 Hz)
        run_transform;
        check("TC2 peak at bin 12", peak_index, 12, 12);
        check("TC2 amplitude 500 mV x 16", amplitude[12], 7990, 8010);
        check("TC2 neighbor is half because of the Hann window", amplitude[13], 3980, 4020);
        check("TC2 other bins below 0.5 mV", largest_other, 0, 8);
        check("TC2 constant level removed", amplitude[0], 0, 8);

        load_two_tones(12.5, 500, 0.0, 0, 1650); //TC3: tan so nam giua 2 o
        run_transform;
        check("TC3 amplitude between two bins", amplitude[12], 6750, 6830); //Cua so Hann con lai 85 phan tram
        check("TC3 both neighbors equal", amplitude[12] - amplitude[13], -40, 40);

        load_two_tones(37.0, 800, 184.0, 100, 2000); //TC4: am to 3 kHz va am nho 15 kHz
        run_transform;
        check("TC4 loud tone at bin 37", peak_index, 37, 37);
        check("TC4 quiet tone at bin 184", second_index, 184, 184);
        check("TC4 quiet amplitude 100 mV x 16", amplitude[184], 1590, 1610);

        load_two_tones(100.0, 2040, 0.0, 0, 2047); //TC5: gan het thang do, khong duoc tran so
        run_transform;
        check("TC5 full scale without overflow", amplitude[100], 32600, 32680);
        check("TC5 other bins stay small", largest_other, 0, 16);

        avalon_read(ADDRESS_CYCLE_COUNT, read_value); //TC6: thoi gian tinh
        check("TC6 finished in less than 1 ms", read_value, 30000, 50000);

        load_two_tones(12.0, 500, 0.0, 0, 1650); //TC7: ghi mau trong luc dang tinh thi bi bo qua
        avalon_write(ADDRESS_CONTROL, 32'd1);
        for (index = 0; index < SAMPLE_COUNT; index = index + 1)
        begin
            avalon_write(index, 32'd0); //Co tinh pha du lieu
        end
        run_transform;
        check("TC7 samples protected while busy", amplitude[12], 7990, 8010);

        $display(""); //Dong trong
        $display("aegis_spectrum_analyzer: %0d PASS, %0d FAIL", pass_count, fail_count); //Tong ket
        $display(""); //Dong trong
        $stop; //Dung mo phong
    end
endmodule
