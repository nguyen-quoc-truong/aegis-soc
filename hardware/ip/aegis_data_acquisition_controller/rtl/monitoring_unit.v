//Khoi giam sat dong co: PI phan cung, micro (bo loc va nhan ra tan so), dong dien dong co va cac nguon loi moi
module monitoring_unit(
    input iClock, //Clock 50 MHz
    input iReset_n, //Reset muc thap, bat dong bo
    input iWriteStrobe, //Nios II dang ghi thanh ghi
    input [4:0] iAddress, //Dia chi thanh ghi
    input [31:0] iWriteData, //Du lieu ghi
    output reg [31:0] oReadData, //Du lieu doc cua 4 thanh ghi moi
    output [3:0] oControlBits, //CONTROL bit 8:5 de doc lai
    output [3:0] oThirdConfig, //ADC_CONFIG bit 14:11 de doc lai
    input iSampleStart, //Xung bat dau 1 lan do ADC
    input iScanEnable, //Dang doc luan phien
    input iScanSelect, //Bang 0: luot thu nhat, bang 1: luot cua micro
    input [2:0] iFirstChannel, //Kenh vong dieu khien
    input [2:0] iSecondChannel, //Kenh micro
    output [2:0] oFirstSlotChannel, //Kenh do o luot thu nhat, luan phien kenh dieu khien va kenh dong dien
    input iSampleDone, //Xung co mau ADC moi
    input [2:0] iSampleChannel, //Kenh cua mau
    input [11:0] iSample, //Gia tri mau
    input iAverageClear, //Bat dau lai bo trung binh
    input [2:0] iAverageExponent, //Trung binh 2^N mau
    input [11:0] iMeasured, //Dien ap trung binh cua vong dieu khien
    input iAdcEnable, //ADC dang bat
    input [15:0] iMaximumDuty, //Chu ky PWM kenh 0
    input iFault, //He thong dang co loi
    input iFaultClear, //Xung xoa loi
    output oDmaSampleValid, //Xung co mau cho DMA
    output [2:0] oDmaSampleChannel, //Kenh cua mau cho DMA
    output [11:0] oDmaSample, //Gia tri mau cho DMA, da loc neu bat bo loc
    output oPiEnable, //Bang 1: PWM kenh 0 lay duty cua PI phan cung
    output [15:0] oPiDuty, //Duty do PI phan cung tinh
    output oFaultRequest, //Xung yeu cau bao loi
    output reg [2:0] oFaultSources //Bit 0 mat dieu khien, bit 1 nhan ra am, bit 2 qua dong
);
    localparam ADDRESS_CONTROL = 5'h00; //Them bit 5 den 8
    localparam ADDRESS_ADC_CONFIG = 5'h01; //Them bit 11 den 14
    localparam ADDRESS_MONITOR = 5'h0F; //Chi doc: bit 27:16 dong dien, bit 15:0 bien do am
    localparam ADDRESS_PI_SETPOINT = 5'h1D; //Bit 27:16 gioi han dong dien, bit 11:0 diem dat
    localparam ADDRESS_PI_GAINS = 5'h1E; //Bit 31:16 Ki, bit 15:0 Kp, deu nhan 1024
    localparam ADDRESS_TONE_CONFIG = 5'h1F; //Bit 31:16 nguong bien do, bit 15:0 he so tan so

    reg pi_enable; //CONTROL bit 5
    reg tone_enable; //CONTROL bit 6
    reg current_enable; //CONTROL bit 7
    reg filter_enable; //CONTROL bit 8
    reg third_enable; //ADC_CONFIG bit 11: do them kenh dong dien
    reg [2:0] third_channel; //ADC_CONFIG bit 14:12: kenh dong dien
    reg third_turn; //Bang 1: luot thu nhat ke tiep do kenh dong dien
    reg [11:0] setpoint; //Diem dat, mV
    reg [11:0] current_limit; //Gioi han dong dien, mV cua cam bien
    reg [15:0] proportional_gain; //Kp
    reg [15:0] integral_gain; //Ki
    reg [15:0] tone_threshold; //Nguong bien do am
    reg [15:0] tone_coefficient; //He so ung voi tan so can tim
    reg [11:0] current_average; //Dong dien trung binh moi nhat

    wire microphone_sample = iScanEnable && (iSampleChannel == iSecondChannel); //Mau nay cua micro
    wire microphone_valid = iSampleDone && microphone_sample; //Co mau micro moi
    wire current_valid = iSampleDone && iScanEnable && third_enable && (iSampleChannel == third_channel); //Co mau dong dien moi
    wire filtered_valid; //Co mau micro da loc
    wire [11:0] filtered_sample; //Mau micro da loc
    wire current_average_valid; //Co dong dien trung binh moi
    wire [11:0] current_average_value; //Dong dien trung binh
    wire [15:0] tone_level; //Bien do am can tim
    wire tone_detected; //Xung nhan ra am
    wire clap_mode = (tone_coefficient == 16'd0); //He so bang 0: nghe tieng vo tay thay vi mot tan so
    wire [15:0] goertzel_level; //Bien do cua tan so can tim
    wire [15:0] clap_level; //Bien do lon nhat gan day
    wire goertzel_detected; //Xung nhan ra tan so
    wire clap_detected; //Xung nghe tieng vo tay
    wire control_lost; //Xung mat dieu khien
    wire over_current = current_average_valid && current_enable && (current_average_value > current_limit); //Xung qua dong

    assign oControlBits = {filter_enable, current_enable, tone_enable, pi_enable}; //Dung thu tu bit 8:5
    assign oThirdConfig = {third_channel, third_enable}; //Dung thu tu bit 14:11
    assign oFirstSlotChannel = (iScanEnable && third_enable && third_turn) ? third_channel : iFirstChannel; //0, 1, 2, 1, 0, 1, 2, 1...
    assign oDmaSampleValid = (iSampleDone && ~(filter_enable && microphone_sample)) || (filter_enable && filtered_valid); //Mau micro tho duoc thay bang mau da loc
    assign oDmaSampleChannel = (filter_enable && filtered_valid) ? iSecondChannel : iSampleChannel; //Kenh tuong ung
    assign oDmaSample = (filter_enable && filtered_valid) ? filtered_sample : iSample; //Gia tri tuong ung
    assign oPiEnable = pi_enable; //Chon nguon duty
    assign tone_level = clap_mode ? clap_level : goertzel_level; //Dung chung thanh ghi MONITOR
    assign tone_detected = clap_mode ? clap_detected : goertzel_detected; //Dung chung nguon loi am thanh
    assign oFaultRequest = control_lost || tone_detected || over_current; //Mot trong ba nguon

    always @(posedge iClock, negedge iReset_n) //Khoi 1: cac thanh ghi cau hinh
    begin
        if (~iReset_n) //Reset: tat het tinh nang moi, IP chay nhu ban cu
        begin
            pi_enable <= 1'b0; //Tat
            tone_enable <= 1'b0; //Tat
            current_enable <= 1'b0; //Tat
            filter_enable <= 1'b0; //Tat
            third_enable <= 1'b0; //Tat
            third_channel <= 3'd0; //Chua chon
            setpoint <= 12'd0; //0 mV
            current_limit <= 12'hFFF; //Khong gioi han
            proportional_gain <= 16'd0; //Kp = 0
            integral_gain <= 16'd0; //Ki = 0
            tone_threshold <= 16'hFFFF; //Khong bao gio dat
            tone_coefficient <= 16'd0; //Chua chon tan so
        end
        else if (iWriteStrobe) //Nios II ghi
        begin
            case (iAddress) //Chon thanh ghi
                ADDRESS_CONTROL: //4 bit moi cua CONTROL
                begin
                    pi_enable <= iWriteData[5]; //Bit 5
                    tone_enable <= iWriteData[6]; //Bit 6
                    current_enable <= iWriteData[7]; //Bit 7
                    filter_enable <= iWriteData[8]; //Bit 8
                end
                ADDRESS_ADC_CONFIG: //Kenh thu ba
                begin
                    third_enable <= iWriteData[11]; //Bit 11
                    third_channel <= iWriteData[14:12]; //Bit 14:12
                end
                ADDRESS_PI_SETPOINT: //Diem dat va gioi han dong
                begin
                    setpoint <= iWriteData[11:0]; //12 bit thap
                    current_limit <= iWriteData[27:16]; //Bit 27:16
                end
                ADDRESS_PI_GAINS: //He so PI
                begin
                    proportional_gain <= iWriteData[15:0]; //16 bit thap
                    integral_gain <= iWriteData[31:16]; //16 bit cao
                end
                ADDRESS_TONE_CONFIG: //Cau hinh nhan ra am
                begin
                    tone_coefficient <= iWriteData[15:0]; //16 bit thap
                    tone_threshold <= iWriteData[31:16]; //16 bit cao
                end
                default: //Thanh ghi khac do khoi tren cung xu ly
                begin
                    setpoint <= setpoint; //Giu nguyen
                end
            endcase
        end
    end

    always @(posedge iClock, negedge iReset_n) //Khoi 2: luan phien kenh, luu dong dien va nguon loi
    begin
        if (~iReset_n) //Reset
        begin
            third_turn <= 1'b0; //Bat dau tu kenh dieu khien
            current_average <= 12'd0; //Chua do
            oFaultSources <= 3'd0; //Chua co loi
        end
        else
        begin
            if (~iScanEnable) //Khong doc luan phien
            begin
                third_turn <= 1'b0; //Luon do kenh dieu khien
            end
            else if (iSampleStart && ~iScanSelect) //Vua bat dau luot thu nhat
            begin
                third_turn <= ~third_turn; //Luot thu nhat lan sau doi kenh
            end
            if (current_average_valid) //Co gia tri moi
            begin
                current_average <= current_average_value; //Luu de doc
            end
            if (iFaultClear) //Xoa loi
            begin
                oFaultSources <= 3'd0; //Xoa het nguon
            end
            else
            begin
                oFaultSources <= oFaultSources | {over_current, tone_detected, control_lost}; //Chot nguon loi
            end
        end
    end

    always @(*) //Khoi 3: du lieu doc cua cac thanh ghi moi
    begin
        case (iAddress) //Chon theo dia chi
            ADDRESS_MONITOR: oReadData = {4'd0, current_average, tone_level}; //Hai gia tri giam sat
            ADDRESS_PI_SETPOINT: oReadData = {4'd0, current_limit, 4'd0, setpoint}; //Doc lai
            ADDRESS_PI_GAINS: oReadData = {integral_gain, proportional_gain}; //Doc lai
            ADDRESS_TONE_CONFIG: oReadData = {tone_threshold, tone_coefficient}; //Doc lai
            default: oReadData = 32'd0; //Dia chi du tru
        endcase
    end

    pi_controller hardware_pi( //Bo dieu khien PI
        .iClock (iClock), //Clock chung
        .iReset_n (iReset_n), //Reset chung
        .iEnable (pi_enable && iAdcEnable && ~iFault), //Co loi thi dung va xoa tich phan
        .iSetpoint (setpoint), //Diem dat
        .iMeasured (iMeasured), //Dien ap do duoc
        .iProportionalGain (proportional_gain), //Kp
        .iIntegralGain (integral_gain), //Ki
        .iMaximumDuty (iMaximumDuty), //Duty lon nhat
        .oDuty (oPiDuty), //Duty dua ra PWM kenh 0
        .oControlLost (control_lost) //Dut day ADC hoac mat dieu khien
    );

    fir_filter microphone_filter( //Bo loc cho micro
        .iClock (iClock), //Clock chung
        .iReset_n (iReset_n), //Reset chung
        .iSampleValid (microphone_valid), //Chi nhan mau cua micro
        .iSample (iSample), //Mau tho
        .oSampleValid (filtered_valid), //Co mau da loc
        .oSample (filtered_sample) //Mau da loc
    );

    tone_detector microphone_tone( //Bo nhan ra am
        .iClock (iClock), //Clock chung
        .iReset_n (iReset_n), //Reset chung
        .iEnable (tone_enable && iScanEnable), //Chi chay khi co doc micro
        .iSampleValid (filter_enable ? filtered_valid : microphone_valid), //Dung mau da loc neu bat bo loc
        .iSample (filter_enable ? filtered_sample : iSample), //Gia tri tuong ung
        .iCoefficient (tone_coefficient), //Tan so can tim
        .iThreshold (tone_threshold), //Nguong bien do
                .oLevel (goertzel_level), //Bien do do duoc
        .oLevelValid (), //Khong dung
        .oToneDetected (goertzel_detected) //Nhan ra am
    );

    clap_detector microphone_clap( //Bo nhan ra tieng vo tay
        .iClock (iClock), //Clock chung
        .iReset_n (iReset_n), //Reset chung
        .iEnable (tone_enable && iScanEnable && clap_mode), //Chi chay khi chon nghe vo tay
        .iSampleValid (filter_enable ? filtered_valid : microphone_valid), //Dung mau da loc neu bat bo loc
        .iSample (filter_enable ? filtered_sample : iSample), //Gia tri tuong ung
        .iThreshold (tone_threshold), //Nguong bien do
        .oLevel (clap_level), //Bien do lon nhat gan day
        .oClapDetected (clap_detected) //Nghe tieng vo tay
    );

    averager current_averager( //Bo trung binh cho dong dien dong co
        .iClock (iClock), //Clock chung
        .iReset_n (iReset_n), //Reset chung
        .iClear (iAverageClear), //Bat dau lai khi doi cau hinh
        .iExponent (iAverageExponent), //Cung so mau voi vong dieu khien
        .iValid (current_valid), //Chi nhan mau dong dien
        .iSample (iSample), //Gia tri mau
        .oAverage (current_average_value), //Dong dien trung binh
        .oAverageValid (current_average_valid) //Co gia tri moi
    );
endmodule
