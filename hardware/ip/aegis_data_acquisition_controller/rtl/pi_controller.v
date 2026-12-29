//Bo dieu khien PI bang phan cung: moi 1 ms tinh duty moi, van chay khi CPU bi treo
module pi_controller(
    input iClock, //Clock 50 MHz
    input iReset_n, //Reset muc thap, bat dong bo
    input iEnable, //Bang 1: dieu khien, bang 0: duty 0 va xoa tich phan
    input [11:0] iSetpoint, //Diem dat, mV
    input [11:0] iMeasured, //Gia tri trung binh moi nhat, mV
    input [15:0] iProportionalGain, //Kp nhan 1024
    input [15:0] iIntegralGain, //Ki nhan 1024, cho moi lan cap nhat
    input [15:0] iMaximumDuty, //Duty lon nhat, bang chu ky PWM
    output reg [15:0] oDuty, //Duty dua sang bo tao PWM
    output reg oControlLost //Xung 1 chu ky: ngo ra bao hoa qua lau ma sai so van lon
);
    parameter UPDATE_CYCLES = 50000; //Cap nhat moi 1 ms
    parameter LOST_ERROR = 200; //Sai so tu 200 mV tro len moi tinh la mat dieu khien
    parameter LOST_UPDATES = 100; //Keo dai 100 lan cap nhat, tuc 100 ms

    reg [31:0] update_timer; //Dem chu ky clock giua hai lan cap nhat
    reg [2:0] step; //Buoc dang tinh, 0 la dang cho
    reg signed [12:0] error; //Sai so, mV
    reg signed [31:0] proportional; //Kp nhan sai so
    reg signed [31:0] integral_step; //Ki nhan sai so
    reg signed [31:0] integral; //Tong tich phan, da nhan 1024
    reg signed [31:0] result; //Duty tinh duoc truoc khi gioi han
    reg [15:0] lost_counter; //So lan bao hoa lien tiep

    wire signed [31:0] maximum_duty = {16'd0, iMaximumDuty}; //Doi sang so co dau
    wire signed [31:0] maximum_integral = {6'd0, iMaximumDuty, 10'd0}; //Duty lon nhat nhan 1024
    wire signed [31:0] integral_next = integral + integral_step; //Tich phan neu cong them
    wire at_maximum = (result >= maximum_duty) && (error > 0); //Da mo het ma dien ap van thieu
    wire at_minimum = (result <= 0) && (error < 0); //Da tat het ma dien ap van thua
    wire large_error = (error >= LOST_ERROR) || (error <= -LOST_ERROR); //Sai so lon

    always @(posedge iClock, negedge iReset_n) //Khoi 1: bo dinh thoi va thu tu cac buoc tinh
    begin
        if (~iReset_n) //Reset: cho lan cap nhat dau tien
        begin
            update_timer <= 32'd0; //Dem lai tu dau
            step <= 3'd0; //Dang cho
        end
        else if (~iEnable) //Tat dieu khien
        begin
            update_timer <= 32'd0; //Lan bat sau dem lai tu dau
            step <= 3'd0; //Bo phep tinh do dang
        end
        else if (update_timer == UPDATE_CYCLES - 1) //Du 1 ms
        begin
            update_timer <= 32'd0; //Dem lai
            step <= 3'd1; //Bat dau tinh
        end
        else
        begin
            update_timer <= update_timer + 32'd1; //Dem tiep
            if (step == 3'd4) //Da xong buoc cuoi
            begin
                step <= 3'd0; //Quay ve cho
            end
            else if (step != 3'd0) //Dang tinh
            begin
                step <= step + 3'd1; //Sang buoc ke tiep
            end
        end
    end

    always @(posedge iClock, negedge iReset_n) //Khoi 2: phep tinh PI, moi buoc 1 chu ky clock
    begin
        if (~iReset_n) //Reset: xoa het
        begin
            error <= 13'sd0; //Sai so 0
            proportional <= 32'sd0; //Xoa thanh phan ty le
            integral_step <= 32'sd0; //Xoa phan cong them
            integral <= 32'sd0; //Xoa tich phan
            result <= 32'sd0; //Xoa ket qua
            oDuty <= 16'd0; //Khong mo PWM
        end
        else if (~iEnable) //Tat dieu khien
        begin
            integral <= 32'sd0; //Lan bat sau bat dau tu tich phan 0
            oDuty <= 16'd0; //Khong mo PWM
        end
        else
        begin
            case (step)
                3'd1: //Buoc 1: tinh sai so
                begin
                    error <= $signed({1'b0, iSetpoint}) - $signed({1'b0, iMeasured}); //Duong la dien ap con thap
                end
                3'd2: //Buoc 2: hai phep nhan
                begin
                    proportional <= $signed({1'b0, iProportionalGain}) * error; //Kp x sai so
                    integral_step <= $signed({1'b0, iIntegralGain}) * error; //Ki x sai so
                end
                3'd3: //Buoc 3: cong lai va chia 1024
                begin
                    result <= (proportional + integral) >>> 10; //Dich phai giu dau
                end
                3'd4: //Buoc 4: gioi han duty va cap nhat tich phan
                begin
                    if (result >= maximum_duty) //Vuot muc lon nhat
                    begin
                        oDuty <= iMaximumDuty; //Mo het
                    end
                    else if (result <= 0) //Am hoac bang 0
                    begin
                        oDuty <= 16'd0; //Tat het
                    end
                    else
                    begin
                        oDuty <= result[15:0]; //Dung ket qua tinh duoc
                    end
                    if (~at_maximum && ~at_minimum) //Chong bao hoa: ngo ra da cham gioi han thi khong cong don them
                    begin
                        if (integral_next > maximum_integral) //Vuot gioi han tren
                        begin
                            integral <= maximum_integral; //Giu o gioi han
                        end
                        else if (integral_next < 0) //Duty khong am nen tich phan khong am
                        begin
                            integral <= 32'sd0; //Giu o 0
                        end
                        else
                        begin
                            integral <= integral_next; //Cong don binh thuong
                        end
                    end
                end
                default: //Dang cho
                begin
                    integral <= integral; //Giu nguyen
                end
            endcase
        end
    end

    always @(posedge iClock, negedge iReset_n) //Khoi 3: phat hien mat dieu khien, vi du dut day ADC
    begin
        if (~iReset_n) //Reset: chua co lan bao hoa nao
        begin
            lost_counter <= 16'd0; //Dem tu 0
            oControlLost <= 1'b0; //Khong bao
        end
        else
        begin
            oControlLost <= 1'b0; //Mac dinh khong bao, xung chi dai 1 chu ky
            if (~iEnable) //Tat dieu khien
            begin
                lost_counter <= 16'd0; //Dem lai tu dau
            end
            else if (step == 3'd4) //Moi lan cap nhat xet 1 lan
            begin
                if (~((at_maximum || at_minimum) && large_error)) //Dang dieu khien binh thuong
                begin
                    lost_counter <= 16'd0; //Dem lai tu dau
                end
                else if (lost_counter == LOST_UPDATES - 1) //Da keo dai du lau
                begin
                    lost_counter <= 16'd0; //Dem lai
                    oControlLost <= 1'b1; //Bao mat dieu khien
                end
                else
                begin
                    lost_counter <= lost_counter + 16'd1; //Dem them 1 lan
                end
            end
        end
    end
endmodule
