`timescale 1ns/1ps
module tb_fir_filter(); //Testbench cho bo loc FIR, dua song sin nhieu tan so vao va do bien do ngo ra
    localparam CLOCK_PERIOD_NANOSECONDS = 20; //Chu ky clock 20 ns = 50 MHz
    localparam SAMPLE_CYCLES = 50; //Dua mau vao nhanh hon that (600 chu ky), van du 36 chu ky de tinh

    reg clock; //Clock 50 MHz
    reg reset_n; //Reset muc thap
    reg sample_valid; //Co mau moi
    reg [11:0] sample; //Mau chua loc
    wire filtered_valid; //Co mau da loc
    wire [11:0] filtered; //Mau da loc

    integer sample_number; //So thu tu mau, de tinh goc cua song sin
    integer output_count; //So mau da loc nhan duoc
    integer lowest; //Gia tri nho nhat cua ngo ra
    integer highest; //Gia tri lon nhat cua ngo ra
    integer index; //Bien chay
    integer pass_count; //So phep kiem tra dat
    integer fail_count; //So phep kiem tra sai

    fir_filter device_under_test( //Module can kiem tra
        .iClock (clock), //Clock
        .iReset_n (reset_n), //Reset
        .iSampleValid (sample_valid), //Co mau
        .iSample (sample), //Mau chua loc
        .oSampleValid (filtered_valid), //Co mau da loc
        .oSample (filtered) //Mau da loc
    );

    initial //Tao clock
    begin
        clock = 1'b0; //Bat dau o muc 0
        forever #(CLOCK_PERIOD_NANOSECONDS/2) clock = ~clock; //Dao lien tuc
    end

    always @(posedge clock) //Theo doi ngo ra
    begin
        if (filtered_valid) //Co mau da loc
        begin
            output_count = output_count + 1; //Dem mau
            if (filtered < lowest) //Nho hon truoc
            begin
                lowest = filtered; //Luu lai
            end
            if (filtered > highest) //Lon hon truoc
            begin
                highest = filtered; //Luu lai
            end
        end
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

    task send_sample; //Dua 1 mau vao bo loc
        input [11:0] value; //Gia tri mau
        begin
            @(negedge clock); //Doi tin hieu o canh xuong
            sample = value; //Dat gia tri
            sample_valid = 1'b1; //Bao co mau
            @(negedge clock); //Giu 1 chu ky
            sample_valid = 1'b0; //Het xung
            repeat (SAMPLE_CYCLES - 2) @(negedge clock); //Cho bo loc tinh xong
        end
    endtask

    task play_two_tones; //Phat tong hai song sin quanh muc 1650 mV, roi do bien do ngo ra
        input integer frequency_a; //Tan so thu nhat, Hz
        input integer amplitude_a; //Bien do thu nhat, mV
        input integer frequency_b; //Tan so thu hai, Hz
        input integer amplitude_b; //Bien do thu hai, mV
        begin
            for (index = 0; index < 600; index = index + 1) //600 mau, tuc 7,2 ms
            begin
                if (index == 100) //Bo 100 mau dau, cho bo loc on dinh
                begin
                    lowest = 4095; //Bat dau do lai
                    highest = 0; //Bat dau do lai
                end
                send_sample($rtoi(1650.5 + amplitude_a*$sin(6.283185307*frequency_a*sample_number*0.000012) + amplitude_b*$sin(6.283185307*frequency_b*sample_number*0.000012))); //Lam tron ve mV
                sample_number = sample_number + 1; //Mau ke tiep
            end
        end
    endtask

    initial //Kich ban kiem tra
    begin
        pass_count = 0; //Chua co phep kiem tra nao
        fail_count = 0; //Chua co phep kiem tra nao
        sample_number = 0; //Mau dau tien
        output_count = 0; //Chua co mau ra
        lowest = 4095; //Chua do
        highest = 0; //Chua do
        reset_n = 1'b0; //Giu reset
        sample_valid = 1'b0; //Chua co mau
        sample = 12'd0; //Gia tri 0
        repeat (5) @(negedge clock); //Giu reset 5 chu ky
        reset_n = 1'b1; //Nha reset

        send_sample(12'd4095); //TC1: 1 xung don, ngo ra lan luot la 63 he so
        repeat (31) send_sample(12'd0); //Toi he so giua
        check("TC1 center coefficient", filtered, 392, 393); //4095 x 3142 / 32768 = 392,7
        repeat (40) send_sample(12'd0); //Cho xung di het
        check("TC1 output returns to zero", filtered, 0, 0); //Dung 63 he so
        check("TC1 one output per input", output_count, 72, 72); //Vao bao nhieu ra bay nhieu

        repeat (70) send_sample(12'd1650); //TC2: muc mot chieu cua micro
        check("TC2 constant level kept", filtered, 1650, 1650); //Tong he so bang 1
        repeat (70) send_sample(12'd4095); //Muc lon nhat cua ADC
        check("TC2 full scale without overflow", filtered, 4095, 4095); //Khong bi tran so
        repeat (40) send_sample(12'd0); //Buoc xuong dot ngot, bo loc vot xuong duoi 0 mot chut
        highest = 0; //Bat dau do lai
        repeat (40) send_sample(12'd0); //Doan vot
        check("TC2 no wrap below zero", highest, 0, 60); //Dao dong 1,2 phan tram cua bo loc la binh thuong, thanh gan 4095 moi la sai
        repeat (40) send_sample(12'd4095); //Buoc len dot ngot, bo loc vot qua 4095 mot chut
        lowest = 4095; //Bat dau do lai
        repeat (40) send_sample(12'd4095); //Doan vot
        check("TC2 no wrap above full scale", lowest, 4035, 4095); //Khong duoc quay ve gan 0

        play_two_tones(1000, 500, 0, 0); //TC3: am 1 kHz phai di qua
        check("TC3 amplitude of 1 kHz", (highest - lowest)/2, 490, 505); //Con it nhat 98 phan tram
        play_two_tones(2000, 500, 0, 0); //Am 2 kHz cung di qua
        check("TC3 amplitude of 2 kHz", (highest - lowest)/2, 485, 505); //Con it nhat 97 phan tram
        play_two_tones(8000, 500, 0, 0); //TC4: am 8 kHz phai bi chan
        check("TC4 amplitude of 8 kHz", (highest - lowest)/2, 0, 2); //Con duoi 0,5 phan tram
        play_two_tones(15000, 1500, 0, 0); //Am 15 kHz rat to
        check("TC4 amplitude of 15 kHz", (highest - lowest)/2, 0, 2); //Bi chan
        play_two_tones(1000, 500, 15000, 1000); //TC5: am can nghe lan voi nhieu to gap doi
        check("TC5 1 kHz kept, 15 kHz removed", (highest - lowest)/2, 490, 507); //Chi con am 1 kHz

        $display(""); //Dong trong
        $display("fir_filter: %0d PASS, %0d FAIL", pass_count, fail_count); //Tong ket
        $display(""); //Dong trong
        $stop; //Dung mo phong
    end
endmodule
