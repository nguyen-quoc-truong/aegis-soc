`timescale 1ns/1ps
module tb_tone_detector(); //Testbench cho bo nhan ra tan so, tao song sin giong tin hieu micro
    localparam CLOCK_PERIOD_NANOSECONDS = 20; //Chu ky clock 20 ns = 50 MHz
    localparam SAMPLE_CYCLES = 40; //Dua mau vao nhanh hon that (600 chu ky) de mo phong nhanh
    localparam BLOCK_SAMPLES = 1024; //So mau moi khoi

    reg clock; //Clock 50 MHz
    reg reset_n; //Reset muc thap
    reg enable; //Bat bo do
    reg sample_valid; //Co mau moi
    reg [11:0] sample; //Gia tri mau, mV
    wire [15:0] level; //Bien do do duoc
    wire level_valid; //Co ket qua moi
    wire tone_detected; //Xung nhan ra am

    integer frequency; //Tan so dang phat, Hz
    integer amplitude; //Bien do dang phat, mV
    integer sample_number; //So thu tu mau, de tinh goc cua song sin
    integer detect_count; //So lan nhan ra
    integer index; //Bien chay
    integer pass_count; //So phep kiem tra dat
    integer fail_count; //So phep kiem tra sai

    tone_detector device_under_test( //Module can kiem tra
        .iClock (clock), //Clock
        .iReset_n (reset_n), //Reset
        .iEnable (enable), //Bat
        .iSampleValid (sample_valid), //Co mau
        .iSample (sample), //Gia tri
        .iCoefficient (16'sd32675), //2 x cos(2 x pi x 1000 Hz x 12 us) x 16384: tim am 1000 Hz
        .iThreshold (16'd200), //Tu 200 mV tro len
        .oLevel (level), //Bien do
        .oLevelValid (level_valid), //Co ket qua
        .oToneDetected (tone_detected) //Nhan ra
    );

    initial //Tao clock
    begin
        clock = 1'b0; //Bat dau o muc 0
        forever #(CLOCK_PERIOD_NANOSECONDS/2) clock = ~clock; //Dao lien tuc
    end

    always @(posedge clock) //Dem so lan nhan ra
    begin
        if (tone_detected) //Co xung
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

    task play_blocks; //Phat song sin trong n khoi, moi mau cach nhau 12 us, muc giua 1650 mV
        input integer count; //So khoi
        begin
            for (index = 0; index < count*BLOCK_SAMPLES; index = index + 1) //Tung mau
            begin
                @(negedge clock); //Doi tin hieu o canh xuong
                sample = $rtoi(1650.5 + amplitude*$sin(6.283185307*frequency*sample_number*0.000012)); //Lam tron ve mV
                sample_number = sample_number + 1; //Mau ke tiep
                sample_valid = 1'b1; //Bao co mau
                @(negedge clock); //Giu 1 chu ky
                sample_valid = 1'b0; //Het xung
                repeat (SAMPLE_CYCLES - 2) @(negedge clock); //Cho mau ke tiep, du thoi gian khai can
            end
        end
    endtask

    initial //Kich ban kiem tra
    begin
        pass_count = 0; //Chua co phep kiem tra nao
        fail_count = 0; //Chua co phep kiem tra nao
        detect_count = 0; //Chua nhan ra lan nao
        sample_number = 0; //Mau dau tien
        reset_n = 1'b0; //Giu reset
        enable = 1'b0; //Chua bat
        sample_valid = 1'b0; //Chua co mau
        sample = 12'd0; //Gia tri 0
        frequency = 1000; //Am can tim
        amplitude = 0; //Im lang
        repeat (5) @(negedge clock); //Giu reset 5 chu ky
        reset_n = 1'b1; //Nha reset
        enable = 1'b1; //Bat bo do

        play_blocks(2); //TC1: im lang, chi co muc mot chieu 1650 mV
        check("TC1 level in silence", level, 0, 3); //Gan nhu bang 0

        amplitude = 500; //TC2: am 1000 Hz, bien do 500 mV
        play_blocks(3); //3 khoi, chua du 4 khoi lien tiep
        check("TC2 level of 1000 Hz at 500 mV", level, 485, 515); //Sai so toi da 3 phan tram
        check("TC2 not detected before four blocks", detect_count, 0, 0); //Chua bao
        play_blocks(1); //Khoi thu tu
        check("TC2 detected after four blocks", detect_count, 1, 1); //Phai bao dung 1 lan

        frequency = 1500; //TC3: am khac, to hon
        amplitude = 1000; //1000 mV
        play_blocks(5); //Du lau de bao neu nham
        check("TC3 level of 1500 Hz at 1000 mV", level, 0, 80); //Am khac chi lot qua rat it
        check("TC3 other tone not detected", detect_count, 1, 1); //Khong bao them
        frequency = 440; //Am thap
        play_blocks(5); //Du lau de bao neu nham
        check("TC3 440 Hz not detected", detect_count, 1, 1); //Khong bao them

        frequency = 1000; //TC4: dung am nhung qua nho
        amplitude = 100; //Duoi nguong 200 mV
        play_blocks(5); //Du lau
        check("TC4 level of 1000 Hz at 100 mV", level, 95, 105); //Do van dung
        check("TC4 quiet tone not detected", detect_count, 1, 1); //Khong bao them

        amplitude = 500; //TC5: am bi ngat quang
        play_blocks(3); //Co am 3 khoi
        amplitude = 0; //Mat am
        play_blocks(1); //Im 1 khoi
        amplitude = 500; //Co lai
        play_blocks(3); //Them 3 khoi
        check("TC5 interrupted tone not detected", detect_count, 1, 1); //Phai dem lai tu dau

        enable = 1'b0; //TC6: tat bo do
        repeat (3) @(negedge clock); //Cho vai chu ky
        check("TC6 level after disable", level, 0, 0); //Ve 0

        $display(""); //Dong trong
        $display("tone_detector: %0d PASS, %0d FAIL", pass_count, fail_count); //Tong ket
        $display(""); //Dong trong
        $stop; //Dung mo phong
    end
endmodule
