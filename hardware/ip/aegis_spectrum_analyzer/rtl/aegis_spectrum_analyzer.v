//IP phan tich pho: CPU ghi 1024 mau, ra lenh bat dau, roi doc bien do cua 512 tan so
module aegis_spectrum_analyzer(
    input iClock, //Clock 50 MHz
    input iReset_n, //Reset muc thap, bat dong bo
    input iChipSelect_n, //Avalon: chon slave nay, muc thap
    input iRead_n, //Avalon: lenh doc, muc thap
    input iWrite_n, //Avalon: lenh ghi, muc thap
    input [10:0] iAddress, //Avalon: dia chi tinh theo tu 32 bit
    input [31:0] iWriteData, //Avalon: du lieu ghi
    output [31:0] oReadData //Avalon: du lieu doc, dung o chu ky thu hai cua lenh doc
);
    localparam ADDRESS_CONTROL = 11'h400; //Ghi bit 0: bat dau, doc bit 0: dang tinh
    localparam ADDRESS_CYCLE_COUNT = 11'h401; //So chu ky clock cua lan tinh gan nhat

    wire write_strobe = ~iChipSelect_n && ~iWrite_n; //Dang co lenh ghi
    wire busy; //Mach FFT dang tinh
    wire [15:0] result; //Bien do vua doc
    wire [31:0] cycle_count; //Thoi gian tinh

    assign oReadData = (iAddress == ADDRESS_CONTROL) ? {31'd0, busy} : ((iAddress == ADDRESS_CYCLE_COUNT) ? cycle_count : {16'd0, result}); //Dia chi 0x000 den 0x1FF la bien do

    fast_fourier_transform transform( //Mach FFT
        .iClock (iClock), //Clock chung
        .iReset_n (iReset_n), //Reset chung
        .iSampleWrite (write_strobe && ~iAddress[10] && ~busy), //Dia chi 0x000 den 0x3FF la mau
        .iSampleIndex (iAddress[9:0]), //So thu tu mau
        .iSample (iWriteData[11:0]), //Gia tri mau
        .iStart (write_strobe && (iAddress == ADDRESS_CONTROL) && iWriteData[0]), //Lenh bat dau
        .oBusy (busy), //Dang tinh
        .iResultIndex (iAddress[8:0]), //Tan so can doc
        .oResult (result), //Bien do
        .oCycleCount (cycle_count) //Thoi gian tinh
    );
endmodule
