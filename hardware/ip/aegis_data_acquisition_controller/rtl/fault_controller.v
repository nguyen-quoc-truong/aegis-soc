//Module dieu khien loi: so sanh gia tri trung binh voi nguong, chot trang thai loi, ghi lai thoi diem va gia tri cua lan loi dau tien
module fault_controller(
    input   iClock, //Clock 50 MHz
    input   iReset_n, //Reset muc thap, bat dong bo
    input   iAverageValid, //Bang 1 khi co gia tri trung binh moi tu averager
    input   [11:0]  iAverage, //Gia tri trung binh (don vi mV)
    input   [11:0]  iThresholdHigh, //Nguong tren
    input   [11:0]  iThresholdLow, //Nguong duoi, bang 0 nghia la tat nguong duoi
    input   iSoftwareFault, //Xung 1 chu ky: loi gia lap do firmware tao ra
    input   iClear, //Xung 1 chu ky: xoa trang thai loi
    input   [31:0]  iTimestamp, //Bo dem thoi gian cua IP
    output reg  oFault, //Bang 1 khi dang co loi (duoc chot)
    output reg  oFaultHigh, //Nguon loi: vuot nguong tren
    output reg  oFaultLow,  //Nguon loi: duoi nguong duoi
    output reg  oFaultSoftware, //Nguon loi: loi phan mem
    output reg [31:0] oFaultTime, //Thoi diem cua lan loi dau tien
    output reg [11:0] oFaultValue, //Gia tri trung binh luc loi dau tien (loi phan mem thi bang 0)
    output reg  oFaultEvent //Xung 1 chu ky khi bat dau loi, dung de bao ngat
);
    //Dieu kien loi nguong tren: chi xet khi co gia tri moi, so sanh nghiem ngat
    wire high_condition = iAverageValid && (iAverage > iThresholdHigh);
    //Dieu kien loi nguong duoi: chi xet khi nguong duoi khac 0
    wire low_condition = iAverageValid && (iThresholdLow != 12'd0) && (iAverage < iThresholdLow);
    //Dieu kien loi phan mem
    wire software_condition = iSoftwareFault;
    //Loi phan cung: nguong tren hoac nguong duoi
    wire hardware_condition = high_condition || low_condition;
    //Co bat ky loi nao
    wire any_condition = hardware_condition || software_condition;

    always @(posedge iClock, negedge iReset_n)
    begin
        if (~iReset_n)
        begin
        // Reset: xoa tat ca ngo ra
        oFault <= 1'b0;
        oFaultHigh <= 1'b0;
        oFaultLow <= 1'b0;
        oFaultSoftware <= 1'b0;
        oFaultTime <= 32'd0;
        oFaultValue <= 12'd0;
        oFaultEvent <= 1'b0;
        end
        else
        begin
            //Mac dinh xung su kien ve 0, chi bat len 1 chu ky khi bat dau loi
            oFaultEvent <= 1'b0;
            if (iClear)
            begin
                //Lenh xoa co uu tien cao nhat: xoa trang thai loi va nhat ky loi
                oFault <= 1'b0;
                oFaultHigh <= 1'b0;
                oFaultLow <= 1'b0;
                oFaultSoftware <= 1'b0;
                oFaultTime <= 32'd0;
                oFaultValue <= 12'd0;
            end
            else
            begin
                //Bat bit nguon loi tuong ung (co the nhieu nguon cung luc nen dung if rieng)
                if (high_condition)
                begin
                    oFaultHigh <= 1'b1;
                end
                if (low_condition)
                begin
                    oFaultLow <= 1'b1;
                end
                if (software_condition)
                begin
                    oFaultSoftware <= 1'b1;
                end
                //Chi ghi thoi diem, gia tri va phat xung su kien o lan loi dau tien
                if (any_condition && !oFault)
                begin
                    oFault <= 1'b1;
                    oFaultTime <= iTimestamp;
                    oFaultEvent <= 1'b1;
                    if (hardware_condition)
                    begin
                        //Loi phan cung: ghi lai gia tri do duoc
                        oFaultValue <= iAverage;
                    end
                    else
                    begin
                        //Loi phan mem: khong co gia tri do, ghi 0
                        oFaultValue <= 12'd0;
                    end
                end
            end
        end
    end
endmodule