//Module DMA: gom 2 mau ADC thanh 1 tu 32 bit, roi tu ghi vao bo nho qua Avalon master, khong can CPU
module sample_dma_writer(
    input iClock, //Clock 50 MHz
    input iReset_n, //Reset muc thap, bat dong bo
    input iEnable, //Bang 1: DMA chay, bang 0: dung va quay ve dau vung nho
    input [31:0] iBaseAddress, //Dia chi byte dau tien cua vung nho
    input [23:0] iLengthWords, //Do dai vung nho tinh theo tu 32 bit, phai la so chan, 24 bit de dung duoc SDRAM 64 MB
    input iSampleValid, //Xung 1 chu ky: co mau ADC moi
    input [2:0] iSampleChannel, //Kenh cua mau
    input [11:0] iSample, //Gia tri cua mau
    output [31:0] oMasterAddress, //Avalon master: dia chi ghi
    output reg oMasterWrite_n, //Avalon master: lenh ghi, muc thap
    output reg [31:0] oMasterWriteData, //Avalon master: du lieu ghi
    input iMasterWaitRequest, //Avalon master: bang 1 la bus dang ban, phai cho
    output reg [23:0] oWordIndex, //Vi tri tu se ghi tiep theo
    output reg oHalfEvent, //Xung 1 chu ky: vua ghi xong nua dau
    output reg oFullEvent, //Xung 1 chu ky: vua ghi xong nua sau
    output reg [31:0] oLostCount //Tong so mau bi mat tu luc reset
);
    reg first_sample_valid; //Bang 1 khi da giu mau thu nhat, dang cho mau thu hai
    reg [15:0] first_sample; //Mau thu nhat da dong goi

    wire running = iEnable && (iLengthWords != 24'd0); //Chi chay khi duoc bat va vung nho co do dai
    wire [15:0] packed_sample = {1'b0, iSampleChannel, iSample}; //16 bit: 1 bit trong, 3 bit kenh, 12 bit gia tri
    wire word_ready = running && iSampleValid && first_sample_valid; //Du 2 mau, co the ghi
    wire write_active = ~oMasterWrite_n; //Dang co lenh ghi tren bus
    wire write_done = write_active && !iMasterWaitRequest; //Bus nhan xong o chu ky nay
    wire last_word = (oWordIndex == iLengthWords - 24'd1); //Tu cuoi cung cua vung nho
    wire last_word_of_first_half = (oWordIndex == {1'b0, iLengthWords[23:1]} - 24'd1); //Tu cuoi cung cua nua dau

    assign oMasterAddress = iBaseAddress + {6'd0, oWordIndex, 2'b00}; //Moi tu 4 byte nen nhan 4

    always @(posedge iClock, negedge iReset_n) //Khoi 1: gom 2 mau thanh 1 tu
    begin
        if (~iReset_n) //Reset: chua giu mau nao
        begin
            first_sample_valid <= 1'b0; //Chua co mau thu nhat
            first_sample <= 16'd0; //Xoa mau cu
        end
        else if (~running) //DMA dang dung: bo mau le con sot
        begin
            first_sample_valid <= 1'b0; //Lan chay sau bat dau lai tu mau thu nhat
        end
        else if (iSampleValid) //Co mau moi
        begin
            first_sample_valid <= ~first_sample_valid; //Luan phien mau thu nhat, mau thu hai
            if (~first_sample_valid) //Day la mau thu nhat
            begin
                first_sample <= packed_sample; //Giu lai de cho mau thu hai
            end
        end
    end
    always @(posedge iClock, negedge iReset_n) //Khoi 2: phat lenh ghi ra bus Avalon
    begin
        if (~iReset_n) //Reset: khong ghi
        begin
            oMasterWrite_n <= 1'b1; //Khong co lenh ghi
            oMasterWriteData <= 32'd0; //Xoa du lieu
            oLostCount <= 32'd0; //Chua mat mau nao
        end
        else if (word_ready && (oMasterWrite_n || write_done)) //Du 2 mau va bus dang ranh
        begin
            oMasterWrite_n <= 1'b0; //Phat lenh ghi
            oMasterWriteData <= {packed_sample, first_sample}; //Mau cu o 16 bit thap, mau moi o 16 bit cao
        end
        else
        begin
            if (write_done) //Bus da nhan xong
            begin
                oMasterWrite_n <= 1'b1; //Tha lenh ghi
            end
            if (word_ready) //Du 2 mau nhung tu truoc chua ghi xong
            begin
                oLostCount <= oLostCount + 32'd2; //Bo 2 mau nay va dem lai
            end
        end
    end
    always @(posedge iClock, negedge iReset_n) //Khoi 3: vi tri ghi va su kien bao cho CPU
    begin
        if (~iReset_n) //Reset: ve dau vung nho
        begin
            oWordIndex <= 24'd0; //Tu dau tien
            oHalfEvent <= 1'b0; //Khong co su kien
            oFullEvent <= 1'b0; //Khong co su kien
        end
        else
        begin
            oHalfEvent <= write_done && last_word_of_first_half; //Vua ghi xong nua dau
            oFullEvent <= write_done && last_word; //Vua ghi xong nua sau
            if (write_done) //Ghi xong 1 tu
            begin
                oWordIndex <= last_word ? 24'd0 : oWordIndex + 24'd1; //Het vung nho thi quay ve dau
            end
            else if (~running && ~write_active) //DMA dung va bus da ranh
            begin
                oWordIndex <= 24'd0; //Lan chay sau ghi lai tu dau
            end
        end
    end
endmodule
