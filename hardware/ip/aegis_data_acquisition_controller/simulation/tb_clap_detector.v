`timescale 1ns/1ps
module tb_clap_detector(); //Testbench cho bo nhan ra tieng vo tay, tao am bat dot ngot va am lon dan
    localparam CLOCK_PERIOD_NANOSECONDS = 20; //Chu ky clock 20 ns = 50 MHz
    localparam SAMPLE_CYCLES = 4; //Dua mau vao nhanh hon that (600 chu ky) de mo phong nhanh
    localparam [15:0] THRESHOLD = 16'd600; //Nguong vo tay, mV
    localparam OFFSET = 1650; //Muc giua cua micro, mV

    reg clock; //Clock 50 MHz
    reg reset_n; //Reset muc thap
    reg enable; //Bat bo nhan ra
    reg sample_valid; //Co mau moi
    reg [11:0] sample; //Gia tri mau, mV
    wire [15:0] level; //Bien do lon nhat gan day
    wire clap_detected; //Xung nghe tieng vo tay

    real amplitude; //Bien do dang phat, mV
    integer sample_number; //So thu tu mau, de tinh goc cua song sin
    integer detect_count; //So xung nhan ra
    integer index; //Bien chay
    integer pass_count; //So phep kiem tra dat
    integer fail_count; //So phep kiem tra sai

    clap_detector device_under_test( //Module can kiem tra
        .iClock (clock), //Clock
        .iReset_n (reset_n), //Reset
        .iEnable (enable), //Bat
        .iSampleValid (sample_valid), //Co mau
        .iSample (sample), //Gia tri
        .iThreshold (THRESHOLD), //Nguong
        .oLevel (level), //Bien do
        .oClapDetected (clap_detected) //Nghe tieng vo tay
    );

    initial //Tao clock
    begin
        clock = 1'b0; //Bat dau o muc 0
        forever #(CLOCK_PERIOD_NANOSECONDS/2) clock = ~clock; //Dao lien tuc
    end

    always @(posedge clock) //Dem so xung
    begin
        if (clap_detected) //Co xung
        begin
            detect_count <= detect_count + 1; //Them 1 lan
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

    task play_sample; //Dua 1 mau cua song sin 1500 Hz voi bien do hien tai
        begin
            @(negedge clock); //Doi canh xuong de tin hieu on dinh truoc canh len
            sample = $rtoi(OFFSET + amplitude*$sin(2.0*3.14159265*1500.0*sample_number*0.000012)); //Moi mau cach nhau 12 us
            sample_valid = 1'b1; //Co mau
            @(negedge clock); //1 chu ky
            sample_valid = 1'b0; //Het xung
            repeat (SAMPLE_CYCLES - 1) @(negedge clock); //Cho mau ke tiep
            sample_number = sample_number + 1; //Sang mau moi
        end
    endtask

    task play_steady; //Phat bien do khong doi
        input real wanted_amplitude; //Bien do, mV
        input integer count; //So mau
        begin
            amplitude = wanted_amplitude; //Dat bien do
            for (index = 0; index < count; index = index + 1)
            begin
                play_sample; //Tung mau
            end
        end
    endtask

    task play_clap; //Bat len ngay roi tat dan trong khoang 25 ms
        input real peak_amplitude; //Bien do luc dau, mV
        begin
            amplitude = peak_amplitude; //Bat dau o muc lon nhat
            for (index = 0; index < 8000; index = index + 1)
            begin
                play_sample; //Tung mau
                if (amplitude > 20.0) //Chua ve muc nen
                begin
                    amplitude = amplitude*0.998; //Giam con mot nua sau moi 4 ms
                end
            end
        end
    endtask

    task play_rising; //Lon dan nhu tieng noi hoac tieng huyt sao
        input real peak_amplitude; //Bien do cuoi, mV
        begin
            for (index = 0; index < 2500; index = index + 1) //Tang trong 30 ms
            begin
                amplitude = 20.0 + (peak_amplitude - 20.0)*index/2500.0; //Tang deu
                play_sample; //Tung mau
            end
            play_steady(peak_amplitude, 10000); //Giu 0,12 giay
        end
    endtask

    initial
    begin
        reset_n = 1'b0; //Giu reset
        enable = 1'b0; //Tat
        sample_valid = 1'b0; //Chua co mau
        sample = OFFSET; //Muc giua
        amplitude = 0.0; //Yen lang
        sample_number = 0; //Mau dau tien
        detect_count = 0; //Chua nhan ra
        pass_count = 0; //Chua kiem tra
        fail_count = 0; //Chua sai
        repeat (4) @(negedge clock); //Vai chu ky
        reset_n = 1'b1; //Tha reset

        play_clap(1200.0); //Chua bat
        check("Disabled, claps", detect_count, 0, 0);
        check("Disabled, level", level, 0, 0);

        enable = 1'b1; //Bat
        play_clap(1200.0); //Vo tay ngay luc vua bat
        check("Settling, claps", detect_count, 0, 0);

        play_steady(20.0, 20000); //Yen lang 0,24 giay
        check("Quiet, claps", detect_count, 0, 0);
        check("Quiet, level", level, 15, 40);

        play_clap(1200.0); //Vo tay that
        check("Clap 1200 mV, pulses", detect_count, 1, 8);
        check("Clap 1200 mV, held level", level, 1050, 1250);
        play_steady(20.0, 40000); //Yen lang 0,48 giay
        check("Level returns after the clap", level, 15, 60);

        detect_count = 0; //Dem lai
        play_clap(500.0); //Nho hon nguong
        play_steady(20.0, 20000); //Yen lang
        check("Clap 500 mV below the threshold", detect_count, 0, 0);

        play_rising(1200.0); //Lon dan nhu tieng noi
        check("Slowly rising sound 1200 mV", detect_count, 0, 0);
        play_steady(20.0, 20000); //Yen lang

        amplitude = 20.0; //Nen yen
        for (index = 0; index < 20; index = index + 1) //20 xung nhieu, moi xung 1 mau
        begin
            @(negedge clock); //Doi canh xuong
            sample = 12'd3200; //Vot len 1550 mV
            sample_valid = 1'b1; //Co mau
            @(negedge clock); //1 chu ky
            sample_valid = 1'b0; //Het xung
            repeat (200) //Khoang cach giua cac xung lon hon 1 khoi
            begin
                play_sample; //Mau binh thuong
            end
        end
        check("Single sample spikes", detect_count, 0, 0);

        play_rising(250.0); //Dong co on 250 mV
        play_clap(1500.0); //Vo tay khi dong co dang chay
        check("Clap over 250 mV of motor noise", detect_count, 1, 8);

        $display("%0d PASS, %0d FAIL", pass_count, fail_count); //Tong ket
        $finish; //Dung mo phong
    end
endmodule
