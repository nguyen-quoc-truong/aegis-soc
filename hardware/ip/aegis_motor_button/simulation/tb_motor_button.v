`timescale 1ns/1ps
module tb_motor_button(); //Testbench cho nut nhan dong co, thu ca nut kieu nhan bang 0 va nhan bang 1
    localparam CLOCK_PERIOD_NANOSECONDS = 20; //Chu ky clock 20 ns = 50 MHz
    localparam DEBOUNCE_CYCLES = 1000; //Rut ngan 20 ms con 20 us de mo phong nhanh
    localparam PWM_PERIOD = 2500; //20 kHz nhu dong co that

    reg clock; //Clock 50 MHz
    reg reset_n; //Reset muc thap
    reg button; //Muc tai chan GPIO_6
    reg idle_level; //Muc luc khong nhan cua loai nut dang thu
    reg [11:0] duty; //Duty CPU dang ghi, 0 den 2500
    reg [11:0] pwm_counter; //Bo dem PWM
    wire pwm = (pwm_counter < duty); //PWM tu IP
    wire pwm_output; //PWM ra L298N
    wire key_n; //Bao cho Nios II

    integer press_count; //So lan Nios II thay canh xuong cua key_n
    integer high_count; //So chu ky PWM ra o muc 1
    integer high_total; //Ket qua cua lan do gan nhat
    integer index; //Bien chay
    integer pass_count; //So phep kiem tra dat
    integer fail_count; //So phep kiem tra sai

    motor_button #(.DEBOUNCE_CYCLES (DEBOUNCE_CYCLES)) device_under_test( //Module can kiem tra
        .iClock (clock), //Clock
        .iReset_n (reset_n), //Reset
        .iButton (button), //Nut nhan
        .iPwm (pwm), //PWM tu IP
        .oPwm (pwm_output), //PWM ra L298N
        .oKey_n (key_n) //Bao cho Nios II
    );

    initial //Tao clock
    begin
        clock = 1'b0; //Bat dau o muc 0
        forever #(CLOCK_PERIOD_NANOSECONDS/2) clock = ~clock; //Dao lien tuc
    end

    always @(posedge clock, negedge reset_n) //Tao PWM va dem
    begin
        if (~reset_n) //Reset
        begin
            pwm_counter <= 12'd0; //Bat dau chu ky
            high_count <= 0; //Chua dem
        end
        else
        begin
            pwm_counter <= (pwm_counter == PWM_PERIOD - 1) ? 12'd0 : pwm_counter + 12'd1; //Dem vong
            high_count <= high_count + pwm_output; //Dem muc 1
        end
    end

    always @(negedge key_n) //Giong bo bat canh cua khoi key trong Platform Designer
    begin
        press_count = press_count + 1; //Them 1 lan nhan
    end

    task check; //So sanh gia tri thuc te voi gia tri mong doi
        input [8*56-1:0] name; //Ten phep kiem tra
        input integer actual; //Gia tri thuc te
        input integer expected; //Gia tri mong doi
        begin
            if (actual === expected) //Dung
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

    task measure_pwm; //Dem so chu ky muc 1 trong dung 1 chu ky PWM
        integer start; //So dem luc bat dau
        begin
            @(negedge clock); //Doi canh xuong
            start = high_count; //Moc
            repeat (PWM_PERIOD) @(negedge clock); //1 chu ky PWM
            high_total = high_count - start; //So chu ky muc 1
        end
    endtask

    task move_button; //Doi muc cua nut, co rung 10 lan truoc khi dung yen
        input new_level; //Muc cuoi
        begin
            for (index = 0; index < 10; index = index + 1) //Rung
            begin
                button = ~button; //Dao muc
                repeat (37) @(negedge clock); //Ngan hon thoi gian loc
            end
            button = new_level; //Dung yen
            repeat (DEBOUNCE_CYCLES + 10) @(negedge clock); //Cho loc xong
        end
    endtask

    task run_all; //Toan bo phep kiem tra voi 1 loai nut
        input idle; //Muc luc khong nhan
        begin
            $display("Button idle level %0d", idle); //Loai nut dang thu
            idle_level = idle; //Ghi nho
            button = idle; //Khong nhan
            duty = 12'd0; //Dong co dung
            press_count = 0; //Chua nhan
            reset_n = 1'b0; //Giu reset
            repeat (4) @(negedge clock); //Vai chu ky
            reset_n = 1'b1; //Tha reset
            repeat (2*DEBOUNCE_CYCLES) @(negedge clock); //Cho biet muc luc khong nhan
            check("No press after reset", press_count, 0);
            check("Key released", key_n, 1);

            move_button(~idle_level); //Nhan luc dong co dung
            check("Press while stopped is reported once", press_count, 1);
            duty = 12'd1000; //CPU bat dong co 40 %, nut van dang giu
            repeat (2*PWM_PERIOD) @(negedge clock); //Cho PWM chay
            measure_pwm;
            check("Motor runs after the start press", high_total, 1000);
            move_button(idle_level); //Nha nut
            check("Release is not a press", press_count, 1);
            measure_pwm;
            check("Motor still runs after the release", high_total, 1000);

            move_button(~idle_level); //Nhan luc dong co chay, CPU chua kip lam gi (hoac dang treo)
            check("Press while running is reported once", press_count, 2);
            measure_pwm;
            check("Hardware stops the motor without the processor", high_total, 0);
            move_button(idle_level); //Nha nut, CPU van treo
            repeat (4*PWM_PERIOD) @(negedge clock); //Cho them
            measure_pwm;
            check("Motor stays off after the release", high_total, 0);

            duty = 12'd0; //CPU song lai, xu ly nut nhan va dua duty ve 0
            repeat (5*PWM_PERIOD) @(negedge clock); //Hon 3 chu ky PWM
            move_button(~idle_level); //Nhan lan nua de chay
            duty = 12'd2000; //CPU bat dong co 80 %
            repeat (2*PWM_PERIOD) @(negedge clock); //Cho PWM chay
            measure_pwm;
            check("Motor starts again on the next press", high_total, 2000);
            check("Total presses", press_count, 3);
            move_button(idle_level); //Nha nut
        end
    endtask

    initial
    begin
        pass_count = 0; //Chua kiem tra
        fail_count = 0; //Chua sai
        run_all(1'b1); //Nut nhan bang 0
        run_all(1'b0); //Nut nhan bang 1
        $display("%0d PASS, %0d FAIL", pass_count, fail_count); //Tong ket
        $finish; //Dung mo phong
    end
endmodule
