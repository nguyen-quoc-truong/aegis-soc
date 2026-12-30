//Bo nhan ra tieng vo tay: am bat len rat nhanh tu nen dang yen, khac voi tieng noi va tieng dong co
module clap_detector(
    input iClock, //Clock 50 MHz
    input iReset_n, //Reset muc thap, bat dong bo
    input iEnable, //Bang 1: nghe lien tuc
    input iSampleValid, //Xung 1 chu ky: co mau moi cua kenh micro
    input [11:0] iSample, //Gia tri mau, mV
    input [15:0] iThreshold, //Bien do tu muc nay tro len moi tinh la vo tay, mV
    output reg [15:0] oLevel, //Bien do lon nhat trong khoang 0,2 giay gan day, mV
    output reg oClapDetected //Xung 1 chu ky: vua nghe tieng vo tay
);
    parameter BLOCK_BITS = 7; //Moi khoi 128 mau, khoang 1,5 ms
    parameter OFFSET_SHIFT = 12; //Muc giua cua micro thay doi cham, khoang 49 ms
    parameter BACKGROUND_SHIFT = 3; //Do on nen la trung binh khoang 8 khoi, 12 ms
    parameter LOUD_SAMPLES = 4; //It nhat 4 mau vuot nguong trong 1 khoi, de bo qua xung nhieu le
    parameter HOLD_BLOCKS = 128; //Giu so hien thi va cho on dinh sau khi bat, khoang 0,2 giay

    reg [11+OFFSET_SHIFT:0] offset_sum; //Muc giua nhan 4096
    reg [BLOCK_BITS-1:0] sample_index; //So thu tu mau trong khoi
    reg [11:0] peak; //Bien do lon nhat trong khoi
    reg [BLOCK_BITS:0] loud_count; //So mau vuot nguong trong khoi
    reg [11+BACKGROUND_SHIFT:0] background_sum; //Do on nen nhan 8
    reg [7:0] hold_counter; //So khoi con giu so hien thi
    reg [7:0] settle_counter; //So khoi con cho on dinh
    reg block_done; //Bang 1: vua het 1 khoi, tinh ket qua

    wire [11:0] offset = offset_sum[11+OFFSET_SHIFT:OFFSET_SHIFT]; //Muc giua, khoang 1650 mV
    wire [11:0] magnitude = (iSample >= offset) ? (iSample - offset) : (offset - iSample); //Bien do, luon duong
    wire [11:0] background = background_sum[11+BACKGROUND_SHIFT:BACKGROUND_SHIFT]; //Do on nen
    wire loud = ({4'd0, magnitude} >= iThreshold); //Mau nay vuot nguong
    wire sudden = (peak[11:2] >= background); //Lon gap 4 lan do on nen: am bat len dot ngot

    always @(posedge iClock, negedge iReset_n)
    begin
        if (~iReset_n) //Reset: xoa het
        begin
            offset_sum <= {12'd1650, {OFFSET_SHIFT{1'b0}}}; //Doan truoc muc giua cua micro
            sample_index <= {BLOCK_BITS{1'b0}}; //Mau dau tien
            peak <= 12'd0; //Chua co am
            loud_count <= {(BLOCK_BITS+1){1'b0}}; //Chua co mau vuot nguong
            background_sum <= {(12+BACKGROUND_SHIFT){1'b0}}; //Nen yen lang
            hold_counter <= 8'd0; //Khong giu
            settle_counter <= HOLD_BLOCKS; //Cho on dinh
            block_done <= 1'b0; //Chua het khoi
            oLevel <= 16'd0; //Bien do 0
            oClapDetected <= 1'b0; //Khong bao
        end
        else if (~iEnable) //Tat: bo khoi dang do
        begin
            sample_index <= {BLOCK_BITS{1'b0}}; //Mau dau tien
            peak <= 12'd0; //Xoa
            loud_count <= {(BLOCK_BITS+1){1'b0}}; //Xoa
            background_sum <= {(12+BACKGROUND_SHIFT){1'b0}}; //Xoa
            hold_counter <= 8'd0; //Khong giu
            settle_counter <= HOLD_BLOCKS; //Lan bat sau phai cho on dinh lai
            block_done <= 1'b0; //Chua het khoi
            oLevel <= 16'd0; //Bien do 0
            oClapDetected <= 1'b0; //Khong bao
        end
        else
        begin
            oClapDetected <= 1'b0; //Xung chi dai 1 chu ky
            block_done <= 1'b0; //Xung chi dai 1 chu ky
            if (iSampleValid) //Co mau moi
            begin
                offset_sum <= offset_sum + iSample - offset; //Muc giua di theo tin hieu rat cham
                sample_index <= sample_index + 1'b1; //Tu quay ve 0 khi het khoi
                block_done <= (sample_index == {BLOCK_BITS{1'b1}}); //Mau cuoi cua khoi
                if (magnitude > peak) //Lon hon cac mau truoc
                begin
                    peak <= magnitude; //Luu lai
                end
                if (loud) //Vuot nguong
                begin
                    loud_count <= loud_count + 1'b1; //Them 1 mau
                end
            end
            if (block_done) //Het khoi: 2 mau cach nhau 600 chu ky nen khong trung voi mau moi
            begin
                peak <= 12'd0; //Khoi moi
                loud_count <= {(BLOCK_BITS+1){1'b0}}; //Khoi moi
                background_sum <= background_sum + peak - background; //Cap nhat do on nen
                if ({4'd0, peak} >= oLevel || hold_counter == 8'd0) //Co so lon hon, hoac so cu da giu du lau
                begin
                    oLevel <= {4'd0, peak}; //Hien so moi
                    hold_counter <= HOLD_BLOCKS - 1; //Giu 0,2 giay de may tinh kip doc
                end
                else
                begin
                    hold_counter <= hold_counter - 1'b1; //Giu so cu
                end
                if (settle_counter != 8'd0) //Moi bat: muc giua chua dung
                begin
                    settle_counter <= settle_counter - 1'b1; //Cho tiep
                end
                else if (loud_count >= LOUD_SAMPLES && sudden) //Du to va du dot ngot
                begin
                    oClapDetected <= 1'b1; //Bao vo tay
                end
            end
        end
    end
endmodule
