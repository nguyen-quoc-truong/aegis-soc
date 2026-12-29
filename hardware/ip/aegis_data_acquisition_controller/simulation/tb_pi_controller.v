`timescale 1ns/1ps
module tb_pi_controller(); //Testbench cho bo dieu khien PI, co mo hinh mach RC 10 kOhm, 1 uF
    localparam CLOCK_PERIOD_NANOSECONDS = 20; //Chu ky clock 20 ns = 50 MHz
    localparam UPDATE_CYCLES = 50; //Rut ngan 1 lan cap nhat con 50 chu ky de mo phong nhanh

    reg clock; //Clock 50 MHz
    reg reset_n; //Reset muc thap
    reg enable; //Bat dieu khien
    reg [11:0] setpoint; //Diem dat, mV
    reg wire_broken; //Bang 1: gia lap dut day ADC, gia tri do bang 0
    wire [11:0] measured; //Gia tri ADC do duoc
    wire [15:0] duty; //Duty do bo dieu khien tinh
    wire control_lost; //Xung bao mat dieu khien

    integer voltage; //Dien ap tren tu, don vi 1/1000 mV
    integer update_counter; //Dem chu ky cho mo hinh mach RC
    integer lost_count; //So xung mat dieu khien
    integer highest; //Dien ap cao nhat, mV, de tinh vot lo
    integer pass_count; //So phep kiem tra dat
    integer fail_count; //So phep kiem tra sai

    wire signed [31:0] target_voltage = duty*3300; //Muc dien ap ma PWM keo toi, 1/1000 mV, co dau de tru duoc
    assign measured = wire_broken ? 12'd0 : voltage/1000; //Dut day thi ADC doc ra 0

    pi_controller #(.UPDATE_CYCLES (UPDATE_CYCLES)) device_under_test( //Module can kiem tra
        .iClock (clock), //Clock
        .iReset_n (reset_n), //Reset
        .iEnable (enable), //Bat dieu khien
        .iSetpoint (setpoint), //Diem dat
        .iMeasured (measured), //Gia tri do
        .iProportionalGain (16'd307), //Kp = 0.3
        .iIntegralGain (16'd31), //Ki = 0.03
        .iMaximumDuty (16'd1000), //Chu ky PWM
        .oDuty (duty), //Duty
        .oControlLost (control_lost) //Mat dieu khien
    );

    initial //Tao clock
    begin
        clock = 1'b0; //Bat dau o muc 0
        forever #(CLOCK_PERIOD_NANOSECONDS/2) clock = ~clock; //Dao lien tuc
    end

    always @(posedge clock) //Mo hinh mach RC: moi lan cap nhat (1 ms) dien ap tien ve muc PWM, hang so thoi gian 10 ms
    begin
        if (~reset_n) //Tu dien xa het
        begin
            voltage <= 0; //0 mV
            update_counter <= 0; //Dem lai
            lost_count <= 0; //Chua co xung nao
            highest <= 0; //Chua do
        end
        else
        begin
            if (control_lost) //Co xung bao
            begin
                lost_count <= lost_count + 1; //Dem xung
            end
            if (voltage/1000 > highest) //Dien ap cao hon truoc
            begin
                highest <= voltage/1000; //Luu lai
            end
            if (update_counter == UPDATE_CYCLES - 1) //Du 1 ms
            begin
                update_counter <= 0; //Dem lai
                voltage <= voltage + (target_voltage - voltage)*95/1000; //1 - exp(-1/10) = 0.095
            end
            else
            begin
                update_counter <= update_counter + 1; //Dem tiep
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

    task wait_milliseconds; //Cho n lan cap nhat, moi lan ung voi 1 ms
        input integer count; //So ms
        begin
            repeat (count*UPDATE_CYCLES) @(negedge clock); //Doi o canh xuong
        end
    endtask

    initial //Kich ban kiem tra
    begin
        pass_count = 0; //Chua co phep kiem tra nao
        fail_count = 0; //Chua co phep kiem tra nao
        reset_n = 1'b0; //Giu reset
        enable = 1'b0; //Chua dieu khien
        setpoint = 12'd1650; //Diem dat 1650 mV
        wire_broken = 1'b0; //Day con tot
        repeat (5) @(negedge clock); //Giu reset 5 chu ky
        reset_n = 1'b1; //Nha reset

        wait_milliseconds(20); //TC1: chua bat thi khong mo PWM
        check("TC1 duty while disabled", duty, 0, 0); //Phai bang 0

        enable = 1'b1; //TC2: bat dieu khien, dien ap phai bam 1650 mV
        wait_milliseconds(200); //Cho on dinh
        check("TC2 voltage at 1650 mV", voltage/1000, 1647, 1653); //Sai lech toi da 3 mV
        check("TC2 duty near 500", duty, 497, 503); //1650/3300 = 50 phan tram
        check("TC2 highest voltage", highest, 1650, 1815); //Vot lo khong qua 10 phan tram

        setpoint = 12'd3000; //TC3: buoc len gan muc toi da
        wait_milliseconds(200); //Cho on dinh
        check("TC3 voltage at 3000 mV", voltage/1000, 2996, 3004); //Sai lech toi da 4 mV
        check("TC3 highest voltage", highest, 2996, 3060); //Chong bao hoa tot thi vot lo khong qua 2 phan tram
        setpoint = 12'd3450; //Cao hon muc 3300 mV cua PWM: ngo ra bao hoa lien tuc
        wait_milliseconds(500); //Bao hoa nua giay
        check("TC3 duty limited", duty, 1000, 1000); //Khong vuot chu ky PWM
        setpoint = 12'd3000; //Quay ve muc dat duoc
        wait_milliseconds(60); //Thoat bao hoa phai nhanh
        check("TC3 leaves saturation quickly", voltage/1000, 2980, 3020); //Tich phan khong bi don qua muc
        enable = 1'b0; //TC4: tat roi bat lai khi dien ap dang cao hon diem dat nhieu
        setpoint = 12'd300; //Diem dat thap nhat
        repeat (3) @(negedge clock); //Du de xoa tich phan
        enable = 1'b1; //Bat lai voi tich phan bang 0
        wait_milliseconds(3); //Ket qua tinh ra la so am
        check("TC4 duty for a negative result", duty, 0, 0); //So am phai thanh 0, khong duoc thanh so rat lon
        wait_milliseconds(200); //Cho on dinh
        check("TC4 voltage at 300 mV", voltage/1000, 296, 304); //Sai lech toi da 4 mV
        check("TC4 no false control loss", lost_count, 0, 0); //Cac buoc lon khong duoc bao nham

        setpoint = 12'd1650; //TC5: dut day ADC khi dang chay
        wait_milliseconds(200); //Dang on dinh
        wire_broken = 1'b1; //Dut day
        wait_milliseconds(80); //Chua du 100 ms
        check("TC5 not reported too early", lost_count, 0, 0); //Chua bao
        wait_milliseconds(60); //Qua 100 ms
        check("TC5 broken wire reported", lost_count, 1, 1); //Phai bao
        enable = 1'b0; //TC6: tat dieu khien nhu khi co loi
        repeat (3) @(negedge clock); //Cho vai chu ky
        check("TC6 duty after disable", duty, 0, 0); //Tat ngay
        wire_broken = 1'b0; //Noi lai day
        wait_milliseconds(100); //Tu xa bot
        enable = 1'b1; //Bat lai
        wait_milliseconds(200); //Cho on dinh
        check("TC6 recovers to 1650 mV", voltage/1000, 1647, 1653); //Chay lai binh thuong

        $display(""); //Dong trong
        $display("pi_controller: %0d PASS, %0d FAIL", pass_count, fail_count); //Tong ket
        $display(""); //Dong trong
        $stop; //Dung mo phong
    end
endmodule