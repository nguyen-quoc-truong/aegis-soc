`timescale 1ns/1ps
//Testbench tu kiem tra cho fault_controller
module tb_fault_controller();
    localparam  CLOCK_PERIOD_NANOSECONDS = 20; //Chu ky Clock 20 ns = 50 MHz
    //Tin hieu dieu khien module (testbench gan gia tri)
    reg clock;
    reg reset_n;
    reg average_valid;
    reg [11:0]  average;
    reg [11:0]  threshold_high;
    reg [11:0]  threshold_low;
    reg software_fault;
    reg clear;
    reg [31:0]  timestamp; //Tu dat gia tri de biet truoc fault_time phai bang bao nhieu
    //Tin hieu doc tu module
    wire    fault;
    wire    fault_high;
    wire    fault_low;
    wire    fault_software;
    wire    [31:0]  fault_time;
    wire    [11:0]  fault_value;
    wire    fault_event;
    integer pass_count; //So phep kiem tra dat
    integer fail_count; //So phep kiem tra sai
    integer fault_event_count; //So xung fault_event da dem duoc
    //Goi module can kiem tra
    fault_controller device_under_test(
        .iClock (clock),
        .iReset_n   (reset_n),
        .iAverageValid  (average_valid),
        .iAverage   (average),
        .iThresholdHigh  (threshold_high),
        .iThresholdLow  (threshold_low),
        .iSoftwareFault (software_fault),
        .iClear (clear),
        .iTimestamp (timestamp),
        .oFault (fault),
        .oFaultHigh (fault_high),
        .oFaultLow   (fault_low),
        .oFaultSoftware (fault_software),
        .oFaultTime (fault_time),
        .oFaultValue    (fault_value),
        .oFaultEvent    (fault_event)
    );
    //Tao clock: dao trang thai moi 10 ns
    initial
    begin
        clock = 1'b0;
        forever #(CLOCK_PERIOD_NANOSECONDS/2) clock = ~clock;
    end
    //Dem so chu ky ma fault_event bang 1
    always  @(posedge clock)
    begin
        if (fault_event)
        begin
            fault_event_count = fault_event_count + 1;
        end
    end
    //So sanh gia tri thuc te voi gia tri mong doi
    task check;
        input [8*48-1:0] name;
        input integer actual;
        input integer expected;
        begin
            if (actual == expected)
            begin
                $display("PASS %0s: %0d", name, actual);
                pass_count = pass_count + 1;
            end
            else
            begin
                $display("FAIL %0s: got %0d, expected %0d", name, actual, expected);
                fail_count = fail_count + 1;
            end
        end
    endtask
    //Gui mot gia tri trung binh moi, average_valid bang 1 trong 1 chu ky
    task send_average;
        input [11:0] value;
        begin
            @(negedge clock);
            average = value;
            average_valid = 1'b1;
            @(negedge clock);
            average_valid = 1'b0;
        end
    endtask
    //Phat xung xoa loi 1 chu ky
    task pulse_clear;
        begin
            @(negedge clock);
            clear = 1'b1;
            @(negedge clock);
            clear = 1'b0;
        end
    endtask
    //Phat xung loi phan mem 1 chu ky
    task pulse_software_fault;
        begin
            @(negedge clock);
            software_fault = 1'b1;
            @(negedge clock);
            software_fault = 1'b0;
        end
    endtask
    //Kich ban kiem tra
    initial
    begin
        //Gia tri ban dau
        pass_count = 0;
        fail_count = 0;
        fault_event_count = 0;
        reset_n = 1'b0;
        average_valid = 1'b0;
        average = 12'd0;
        threshold_high = 12'd3000; //Nguong tren 3000 mV
        threshold_low = 12'd1000; //Nguong duoi 1000 mV
        software_fault = 1'b0;
        clear = 1'b0;
        timestamp = 32'd0;
        //TC1: giu reset 5 chu ky, kiem tra trang thai ban dau
        repeat (5) @(negedge clock);
        check("TC1 fault after reset", fault, 0);
        check("TC1 fault events after reset", fault_event_count, 0);
        reset_n = 1'b1;
        //TC2: gia tri binh thuong, khong duoc bao loi
        send_average(12'd2000);
        check("TC2 normal value: no fault", fault, 0);
        //TC3: gia tri bang dung nguong, khong duoc bao loi
        send_average(12'd3000);
        send_average(12'd1000);
        check("TC3 value equal to thresholds: no fault", fault, 0);
        //TC4: vuot nguong tren, phai bao loi va ghi lai thoi diem, gia tri
        timestamp = 32'd1234;
        send_average(12'd3500);
        check("TC4 high threshold: fault", fault, 1);
        check("TC4 high threshold: fault high", fault_high, 1);
        check("TC4 high threshold: fault time", fault_time, 1234);
        check("TC4 high threshold: fault value", fault_value, 3500);
        @(negedge clock); //Doi them 1 chu ky de bo dem kip tang
        check("TC4 high threshold: one fault event", fault_event_count, 1);
        //TC5: loi thu hai khi dang loi, chi bat them bit nguon, thoi diem va gia tri phai giu nguyen cua lan dau, khong co xung su kien moi
        timestamp = 32'd5678;
        send_average(12'd500);
        check("TC5 second fault: fault low", fault_low, 1);
        check("TC5 second fault: time keeps first event", fault_time, 1234);
        check("TC5 second fault: value keeps first event", fault_value, 3500);
        check("TC5 second fault: no new fault event", fault_event_count, 1);
        //TC6: xoa loi, tat ca phai ve 0
        pulse_clear;
        check("TC6 clear: fault", fault, 0);
        check("TC6 clear: fault high", fault_high, 0);
        check("TC6 clear: fault time", fault_time, 0);
        //TC7: tat nguong duoi (bang 0), gia tri 0 khong duoc bao loi
        threshold_low = 12'd0;
        send_average(12'd0);
        check("TC7 low threshold disabled: no fault", fault, 0);
        //TC8: loi phan mem, gia tri ghi lai phai bang 0
        timestamp = 32'd9000;
        pulse_software_fault;
        check("TC8 software fault: fault", fault, 1);
        check("TC8 software fault: fault software", fault_software, 1);
        check("TC8 software fault: fault value", fault_value, 0);
        check("TC8 software fault: fault time", fault_time, 9000);
        //TC9: gia tri vuot nguong nhung khong co average_valid, khong duoc bao loi
        pulse_clear;
        @(negedge clock);
        average = 12'd4000;
        repeat (3) @(negedge clock);
        check("TC9 no fault without average valid", fault, 0);
        $display("");
        $display("fault_controller: %0d PASS, %0d FAIL", pass_count, fail_count);
        $display("");
        $stop;
    end
    //Bo chong treo: dung mo phong neu chay qua lau
    initial
    begin
        #100000;
        $display("TIMEOUT");
        $stop;
    end
endmodule