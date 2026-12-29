//Bo loc FIR thong thap 63 he so, giu am duoi 2 kHz, chan am tu 8 kHz tro len (chu ky lay mau 12 us)
module fir_filter(
    input iClock, //Clock 50 MHz
    input iReset_n, //Reset muc thap, bat dong bo
    input iSampleValid, //Xung 1 chu ky: co mau moi
    input [11:0] iSample, //Mau chua loc, mV
    output reg oSampleValid, //Xung 1 chu ky: co mau da loc
    output reg [11:0] oSample //Mau da loc, mV
);
    localparam LAST_INDEX = 6'd31; //He so giua, bo loc doi xung nen chi can 32 he so cho 63 mau

    reg [11:0] delay_line [0:62]; //63 mau gan nhat, o 0 la moi nhat
    reg [5:0] index; //He so dang tinh
    reg calculating; //Bang 1: dang nhan cong don
    reg product_valid; //Bang 1: product co ket qua cua chu ky truoc
    reg finishing; //Bang 1: da cong het, lam tron o chu ky nay
    reg signed [15:0] coefficient; //He so nhan 32768
    reg signed [31:0] product; //Ket qua nhan cua chu ky truoc
    reg signed [31:0] accumulator; //Tong dang cong don
    integer position; //Bien chay cho thanh ghi dich

    wire signed [13:0] pair_sum = (index == LAST_INDEX) ? {2'b00, delay_line[31]} : {2'b00, delay_line[index]} + {2'b00, delay_line[6'd62 - index]}; //Hai mau doi xung dung chung 1 he so
    wire signed [31:0] rounded = (accumulator + 32'sd16384) >>> 15; //Chia 32768 va lam tron

    always @(*) //Bang he so: cua so Hamming, tan so cat 4 kHz, tong bang 32768 nen muc mot chieu giu nguyen
    begin
        case (index)
            6'd0: coefficient = 16'sd2; //He so 0 va 62
            6'd1: coefficient = 16'sd11; //He so 1 va 61
            6'd2: coefficient = 16'sd20; //He so 2 va 60
            6'd3: coefficient = 16'sd31; //He so 3 va 59
            6'd4: coefficient = 16'sd43; //He so 4 va 58
            6'd5: coefficient = 16'sd55; //He so 5 va 57
            6'd6: coefficient = 16'sd64; //He so 6 va 56
            6'd7: coefficient = 16'sd68; //He so 7 va 55
            6'd8: coefficient = 16'sd61; //He so 8 va 54
            6'd9: coefficient = 16'sd42; //He so 9 va 53
            6'd10: coefficient = 16'sd7; //He so 10 va 52
            6'd11: coefficient = -16'sd44; //He so 11 va 51
            6'd12: coefficient = -16'sd109; //He so 12 va 50
            6'd13: coefficient = -16'sd185; //He so 13 va 49
            6'd14: coefficient = -16'sd264; //He so 14 va 48
            6'd15: coefficient = -16'sd334; //He so 15 va 47
            6'd16: coefficient = -16'sd384; //He so 16 va 46
            6'd17: coefficient = -16'sd400; //He so 17 va 45
            6'd18: coefficient = -16'sd369; //He so 18 va 44
            6'd19: coefficient = -16'sd279; //He so 19 va 43
            6'd20: coefficient = -16'sd123; //He so 20 va 42
            6'd21: coefficient = 16'sd102; //He so 21 va 41
            6'd22: coefficient = 16'sd394; //He so 22 va 40
            6'd23: coefficient = 16'sd743; //He so 23 va 39
            6'd24: coefficient = 16'sd1134; //He so 24 va 38
            6'd25: coefficient = 16'sd1547; //He so 25 va 37
            6'd26: coefficient = 16'sd1958; //He so 26 va 36
            6'd27: coefficient = 16'sd2341; //He so 27 va 35
            6'd28: coefficient = 16'sd2671; //He so 28 va 34
            6'd29: coefficient = 16'sd2925; //He so 29 va 33
            6'd30: coefficient = 16'sd3085; //He so 30 va 32
            6'd31: coefficient = 16'sd3142; //He so giua
            default: coefficient = 16'sd0; //Khong dung toi
        endcase
    end

    always @(posedge iClock, negedge iReset_n)
    begin
        if (~iReset_n) //Reset: xoa het
        begin
            for (position = 0; position < 63; position = position + 1) //Tung o cua thanh ghi dich
            begin
                delay_line[position] <= 12'd0; //Xoa
            end
            index <= 6'd0; //He so dau tien
            calculating <= 1'b0; //Dang cho
            product_valid <= 1'b0; //Chua co ket qua nhan
            finishing <= 1'b0; //Chua xong
            product <= 32'sd0; //Xoa
            accumulator <= 32'sd0; //Xoa
            oSampleValid <= 1'b0; //Chua co mau da loc
            oSample <= 12'd0; //Gia tri 0
        end
        else
        begin
            oSampleValid <= 1'b0; //Xung chi dai 1 chu ky
            finishing <= product_valid && ~calculating; //Phep nhan cuoi cung dang duoc cong
            product_valid <= calculating; //Ket qua nhan co sau 1 chu ky
            if (iSampleValid) //Co mau moi: dich 63 o roi bat dau tinh
            begin
                for (position = 62; position > 0; position = position - 1) //Tu o cu nhat
                begin
                    delay_line[position] <= delay_line[position - 1]; //Lui 1 o
                end
                delay_line[0] <= iSample; //Mau moi nhat vao o 0
                index <= 6'd0; //He so dau tien
                calculating <= 1'b1; //Bat dau
                accumulator <= 32'sd0; //Tong moi
            end
            else if (calculating) //Moi chu ky nhan 1 he so
            begin
                product <= coefficient * pair_sum; //He so x tong 2 mau doi xung
                if (index == LAST_INDEX) //He so cuoi
                begin
                    calculating <= 1'b0; //Het phep nhan
                end
                else
                begin
                    index <= index + 6'd1; //He so ke tiep
                end
            end
            if (product_valid) //Cong ket qua nhan cua chu ky truoc
            begin
                accumulator <= accumulator + product; //Cong don
            end
            if (finishing) //Da cong du 32 lan
            begin
                oSampleValid <= 1'b1; //Bao co mau
                if (rounded < 0) //Vot xuong duoi 0
                begin
                    oSample <= 12'd0; //Giu o 0
                end
                else if (rounded > 4095) //Vot qua muc ADC
                begin
                    oSample <= 12'd4095; //Giu o 4095
                end
                else
                begin
                    oSample <= rounded[11:0]; //Dung ket qua
                end
            end
        end
    end
endmodule
