module aegis_data_acquisition_controller( //IP thu thap du lieu va dieu khien, giao tiep Avalon
    input iClock, //Clock 50 MHz
    input iReset_n, //Reset muc thap, bat dong bo
    input iChipSelect_n, //Avalon: chon slave nay, muc thap
    input iRead_n, //Avalon: lenh doc, muc thap
    input iWrite_n, //Avalon: lenh ghi, muc thap
    input [4:0] iAddress, //Avalon: dia chi thanh ghi tinh theo word
    input [31:0] iWriteData, //Avalon: du lieu ghi tu Nios II
    output reg [31:0] oReadData, //Avalon: du lieu doc tra ve Nios II
    output oInterrupt, //Ngat gui toi Nios II, muc cao
    output oADC_CONVST, //Chan CONVST cua LTC2308
    output oADC_SCK, //Chan SCK cua LTC2308
    output oADC_SDI, //Chan SDI cua LTC2308
    input iADC_SDO, // Chan SDO cua LTC2308
    output [3:0] oPwm, //4 ngo ra PWM
    output [31:0] oMasterAddress, //Avalon master: dia chi DMA ghi
    output oMasterWrite_n, //Avalon master: lenh ghi, muc thap
    output [31:0] oMasterWriteData, //Avalon master: du lieu DMA ghi
    input iMasterWaitRequest //Avalon master: bus dang ban, cong cuoi cung nen khong co dau phay
);
    localparam ADDRESS_CONTROL = 5'h00; //Thanh ghi dieu khien
    localparam ADDRESS_ADC_CONFIG = 5'h01; //Kenh ADC va so mu trung binh
    localparam ADDRESS_SAMPLE_DIVIDER = 5'h02; //Chu ky lay mau
    localparam ADDRESS_STATUS = 5'h03; //Cac co trang thai
    localparam ADDRESS_ADC_RAW_SAMPLE = 5'h04; //Mau tho moi nhat
    localparam ADDRESS_ADC_AVERAGE = 5'h05; // Gia tri trung binh moi nhat
    localparam ADDRESS_FIFO_DATA = 5'h06; //Cong doc FIFO
    localparam ADDRESS_FIFO_COUNT = 5'h07; //So phan tu trong FIFO
    localparam ADDRESS_THRESHOLD_HIGH = 5'h08; //Nguong tren
    localparam ADDRESS_THRESHOLD_LOW = 5'h09; //Nguong duoi
    localparam ADDRESS_FAULT_TIME = 5'h0A; //Thoi diem loi dau tien
    localparam ADDRESS_FAULT_VALUE = 5'h0B; //Gia tri luc loi dau tien
    localparam ADDRESS_INTERRUPT_ENABLE = 5'h0C; //Cho phep ngat
    localparam ADDRESS_INTERRUPT_STATUS = 5'h0D; // Trang thai ngat
    localparam ADDRESS_TIMESTAMP = 5'h0E; //Bo dem thoi gian
    localparam ADDRESS_DMA_CONTROL = 5'h18; //Bat tat DMA
    localparam ADDRESS_DMA_BASE_ADDRESS = 5'h19; //Dia chi dau vung nho DMA ghi vao
    localparam ADDRESS_DMA_LENGTH = 5'h1A; //Do dai vung nho, tinh theo tu 32 bit
    localparam ADDRESS_DMA_WORD_INDEX = 5'h1B; //Vi tri DMA sap ghi
    localparam ADDRESS_DMA_LOST_COUNT = 5'h1C; //So mau DMA lam mat
    localparam MINIMUM_SAMPLE_DIVIDER = 16'd300; //Chu ky lay mau toi thieu, 1 frame SPI mat khoang 140 chu ky

    reg adc_enable; //CONTROL bit 0: bat lay mau ADC
    reg pwm_enable; //CONTROL bit 1: bat PWM
    reg failsafe_enable; //CONTROL bit 2: bat co che cat PWM khi loi
    reg software_fault_pulse; //Xung 1 chu ky khi ghi 1 vao CONTROL bit 3
    reg fault_clear_pulse; //Xung 1 chu ky khi ghi 1 vao CONTROL bit 4
    reg averager_clear_pulse; //Xung 1 chu ky khi ghi ADC_CONFIG, de bo trung binh bat dau lai

    reg [2:0] adc_channel; //ADC_CONFIG bit 2:0: kenh ADC
    reg [2:0] average_exponent; //ADC_CONFIG bit 6:4: lay trung binh 2^N mau
    reg scan_enable; //ADC_CONFIG bit 7: doc luan phien 2 kenh
    reg [2:0] second_channel; //ADC_CONFIG bit 10:8: kenh thu hai khi doc luan phien
    reg scan_select; //Bang 0: luot nay do kenh thu nhat, bang 1: do kenh thu hai
    reg [15:0] sample_divider; //SAMPLE_DIVIDER: so chu ky giua 2 lan lay mau
    reg [11:0] threshold_high; //THRESHOLD_HIGH
    reg [11:0] threshold_low; //THRESHOLD_LOW
    reg [4:0] interrupt_enable; //INTERRUPT_ENABLE
    reg [4:0] interrupt_status; //INTERRUPT_STATUS
    reg dma_enable; //DMA_CONTROL bit 0: bat DMA
    reg [31:0] dma_base_address; //DMA_BASE_ADDRESS
    reg [15:0] dma_length; //DMA_LENGTH
    reg [15:0] pwm_period [0:3]; //PWM_PERIOD cua 4 kenh
    reg [15:0] pwm_duty [0:3]; //PWM_DUTY cua 4 kenh

    reg [31:0] timestamp; //Bo dem thoi gian chay lien tuc
    reg [15:0] sample_timer; //Bo dem chu ky lay mau
    reg sample_start; //Xung 1 chu ky: bat dau mot lan chuyen doi ADC
    reg [11:0] adc_raw_sample; //Gia tri mau tho moi nhat
    reg [2:0] adc_raw_channel; //Kenh cua mau tho moi nhat
    reg new_raw_sample; //Co bao co mau tho moi
    reg [11:0] adc_average; //Gia tri trung binh moi nhat
    reg new_average; //Co bao co gia tri trung binh moi
    reg fifo_half_full_previous; //Gia tri cu cua co FIFO day mot nua, de phat hien canh len
    reg read_second_cycle; //Bang 1 o chu ky thu hai cua moi lan doc Avalon
    integer index; //Bien chay cho vong lap reset mang PWM

    wire [11:0] spi_sample; //Ket qua chuyen doi tu ltc2308_spi_controller
    wire [2:0] spi_channel; //Kenh cua ket qua chuyen doi
    wire spi_done; //Xung bao chuyen doi xong
    wire spi_busy; //Dang chuyen doi
    wire [11:0] average_value; //Gia tri trung binh tu averager
    wire average_valid; //Xung bao co gia tri trung binh moi
    wire [14:0] fifo_read_data; // Phan tu cu nhat trong FIFO
    wire [8:0] fifo_count; //So phan tu trong FIFO
    wire fifo_empty; //FIFO rong
    wire fifo_half_full; //FIFO day mot nua
    wire fifo_full; //FIFO day
    wire fault; //Dang co loi
    wire fault_high; //Nguon loi: vuot nguong tren
    wire fault_low; //Nguon loi: duoi nguong duoi
    wire fault_software; //Nguon loi: loi phan mem
    wire [31:0] fault_time; //Thoi diem loi dau tien
    wire [11:0] fault_value; //Gia tri luc loi dau tien
    wire fault_event; //Xung bao bat dau loi
    wire [15:0] dma_word_index; //Vi tri DMA sap ghi
    wire dma_half_event; //Xung bao DMA ghi xong nua dau
    wire dma_full_event; //Xung bao DMA ghi xong nua sau
    wire [31:0] dma_lost_count; //So mau DMA lam mat
    wire [31:0] monitor_read_data; //Du lieu doc tu monitoring_unit
    wire [3:0] monitor_control_bits; //CONTROL bit 8:5
    wire [3:0] monitor_third_config; //ADC_CONFIG bit 14:11
    wire [2:0] first_slot_channel; //Kenh do o luot thu nhat
    wire dma_sample_valid; //Co mau cho DMA
    wire [2:0] dma_sample_channel; //Kenh cua mau cho DMA
    wire [11:0] dma_sample; //Gia tri mau cho DMA
    wire pi_enable; //Dung PI phan cung
    wire [15:0] pi_duty; //Duty cua PI phan cung
    wire monitor_fault_request; //Yeu cau bao loi tu monitoring_unit
    wire [2:0] monitor_fault_sources; //Bit 0 mat dieu khien, bit 1 nhan ra am, bit 2 qua dong
    wire [15:0] active_duty = pi_enable ? pi_duty : pwm_duty[0]; //Duty dang dung cho PWM kenh 0

    wire read_strobe = ~iChipSelect_n && ~iRead_n; //Dang co lenh doc toi IP
    wire write_strobe = ~iChipSelect_n && ~iWrite_n; //Dang co lenh ghi toi IP (1 chu ky)
    wire read_side_effect = read_strobe && read_second_cycle; //Chi bang 1 o chu ky thu hai cua lan doc

    wire write_control = write_strobe && (iAddress == ADDRESS_CONTROL); //Ghi thanh ghi CONTROL
    wire read_raw_sample_effect = read_side_effect && (iAddress == ADDRESS_ADC_RAW_SAMPLE); //Doc ADC_RAW_SAMPLE: xoa co mau tho moi
    wire read_average_effect = read_side_effect && (iAddress == ADDRESS_ADC_AVERAGE); //Doc ADC_AVERAGE: xoa co trung binh moi
    wire read_fifo_effect = read_side_effect && (iAddress == ADDRESS_FIFO_DATA); //Doc FIFO_DATA: lay mot phan tu ra

    wire [15:0] effective_sample_divider = (sample_divider < MINIMUM_SAMPLE_DIVIDER) ? MINIMUM_SAMPLE_DIVIDER : sample_divider; //Gia tri nho hon 300 thi dung 300
    wire force_off = fault && failsafe_enable; //Cat ca 4 kenh PWM khi co loi va bat fail-safe
    wire [2:0] requested_channel = (scan_enable && scan_select) ? second_channel : first_slot_channel; //Kenh se do o luot nay
    wire average_sample_valid = spi_done && (~scan_enable || (spi_channel == adc_channel)); //Chi kenh thu nhat duoc vao bo trung binh

    wire [4:0] interrupt_set_mask = {dma_full_event, dma_half_event, fault_event, (fifo_half_full && !fifo_half_full_previous), average_valid}; //Bit 4 DMA xong nua sau, bit 3 DMA xong nua dau, bit 2 loi, bit 1 FIFO vua dat mot nua, bit 0 co trung binh moi
    wire [4:0] interrupt_clear_mask = (write_strobe && (iAddress == ADDRESS_INTERRUPT_STATUS)) ? iWriteData[4:0] : 5'd0; //Ghi 1 vao bit nao thi xoa co do
    assign oInterrupt = |(interrupt_status & interrupt_enable); //Ngat bang 1 khi co co ngat duoc cho phep
        
    always @(posedge iClock, negedge iReset_n) //Khoi ghi cac thanh ghi cau hinh tu Avalon
    begin
        if (~iReset_n) //Reset: dua ve gia tri mac dinh theo register map
        begin
            adc_enable <= 1'b0; //Mac dinh tat lay mau
            pwm_enable <= 1'b0; //Mac dinh tat PWM
            failsafe_enable <= 1'b0; //Mac dinh tat fail-safe
            software_fault_pulse <= 1'b0; //Khong co xung loi phan mem
            fault_clear_pulse <= 1'b0; //Khong co xung xoa loi
            averager_clear_pulse <= 1'b0; //Khong co xung xoa bo trung binh
            adc_channel <= 3'd0; //Mac dinh kenh 0
            average_exponent <= 3'd4; //Mac dinh trung binh 16 mau (ADC_CONFIG = 0x40)
            scan_enable <= 1'b0; //Mac dinh chi do 1 kenh
            second_channel <= 3'd0; //Chua chon kenh thu hai
            sample_divider <= 16'd500; //Mac dinh 100 000 mau moi giay
            threshold_high <= 12'hFFF; //Mac dinh khong bao gio vuot nguong tren
            threshold_low <= 12'd0; //Mac dinh tat nguong duoi
            interrupt_enable <= 5'd0; //Mac dinh tat ngat
            dma_enable <= 1'b0; //Mac dinh tat DMA
            dma_base_address <= 32'd0; //Chua co vung nho
            dma_length <= 16'd0; //Do dai 0 nen DMA khong ghi
            for (index=0; index<4; index=index + 1) //Xoa cau hinh 4 kenh PWM
            begin
                pwm_period[index] <= 16'd0; //Chu ky kenh index ve 0
                pwm_duty[index] <= 16'd0; //Do rong xung kenh index ve 0
            end
        end
        else
        begin
            software_fault_pulse <= write_control && iWriteData[3]; //Ghi 1 vao bit 3 tao xung loi phan mem
            fault_clear_pulse <= write_control && iWriteData[4]; //Ghi 1 vao bit 4 tao xung xoa loi
            averager_clear_pulse <= write_strobe && (iAddress == ADDRESS_ADC_CONFIG); //Ghi ADC_CONFIG thi xoa bo trung binh

            if (write_strobe) //Chi cap nhat khi co lenh ghi
            begin
                case (iAddress) //Chon thanh ghi theo dia chi
                    ADDRESS_CONTROL: //Dia chi 0x00
                    begin
                        adc_enable <= iWriteData[0]; //Bit 0
                        pwm_enable <= iWriteData[1]; //Bit 1
                        failsafe_enable <= iWriteData[2]; //Bit 2
                    end
                    ADDRESS_ADC_CONFIG: //Dia chi 0x01
                    begin
                        adc_channel <= iWriteData[2:0]; //Bit 2:0 la kenh
                        average_exponent <= iWriteData[6:4]; //Bit 6:4 la so mu, bit 3 bo trong
                        scan_enable <= iWriteData[7]; //Bit 7 bat doc luan phien
                        second_channel <= iWriteData[10:8]; //Bit 10:8 la kenh thu hai
                    end
                    ADDRESS_SAMPLE_DIVIDER: //Dia chi 0x02
                    begin
                        sample_divider <= iWriteData[15:0]; //Lay 16 bit thap
                    end
                    ADDRESS_THRESHOLD_HIGH: //Dia chi 0x08
                    begin
                        threshold_high <= iWriteData[11:0]; //Lay 12 bit thap
                    end
                    ADDRESS_THRESHOLD_LOW: //Dia chi 0x09
                    begin
                        threshold_low <= iWriteData[11:0]; //Lay 12 bit thap
                    end
                    ADDRESS_INTERRUPT_ENABLE: //Dia chi 0x0C
                    begin
                        interrupt_enable <= iWriteData[4:0]; //Lay 5 bit thap
                    end
                    ADDRESS_DMA_CONTROL: //Dia chi 0x18
                    begin
                        dma_enable <= iWriteData[0]; //Bit 0
                    end
                    ADDRESS_DMA_BASE_ADDRESS: //Dia chi 0x19
                    begin
                        dma_base_address <= iWriteData; //Du 32 bit
                    end
                    ADDRESS_DMA_LENGTH: //Dia chi 0x1A
                    begin
                        dma_length <= iWriteData[15:0]; //Lay 16 bit thap
                    end
                    default: //Cac dia chi con lai
                    begin
                        if (iAddress[4:3] == 2'b10) //Dia chi 0x10 den 0x17: thanh ghi PWM
                        begin
                            if (iAddress[0] == 1'b0) //Dia chi chan la PERIOD
                            begin
                                pwm_period[iAddress[2:1]] <= iWriteData[15:0]; //Bit 2:1 cua dia chi la so kenh
                            end
                            else //Dia chi le la DUTY
                            begin
                                pwm_duty[iAddress[2:1]] <= iWriteData[15:0]; //Bit 2:1 cua dia chi la so kenh
                            end
                        end
                    end
                endcase
            end
        end
    end
    
    always @(posedge iClock, negedge iReset_n) //Khoi cac bo dem, co trang thai va ngat
    begin
        if (~iReset_n) // Reset: xoa het
        begin
            timestamp <= 32'd0; //Bo dem thoi gian ve 0
            sample_timer <= 16'd0; //Bo dem chu ky lay mau ve 0
            sample_start <= 1'b0; //Khong co lenh lay mau
            scan_select <= 1'b0; //Bat dau tu kenh thu nhat
            adc_raw_sample <= 12'd0; //Chua co mau tho
            adc_raw_channel <= 3'd0; //Kenh mau tho ve 0
            new_raw_sample <= 1'b0; //Chua co mau tho moi
            adc_average <= 12'd0; //Chua co gia tri trung binh
            new_average <= 1'b0; //Chua co gia tri trung binh moi
            interrupt_status <= 5'd0; //Khong co co ngat nao
            fifo_half_full_previous <= 1'b0; //FIFO ban dau rong
            read_second_cycle <= 1'b0; //Chua co lan doc nao
        end
        else //Hoat dong binh thuong
        begin
            timestamp <= timestamp + 32'd1; //Tang moi chu ky clock (20 ns)
            if (~scan_enable) //Khong doc luan phien
            begin
                scan_select <= 1'b0; //Luon do kenh thu nhat
            end
            else if (sample_start) //Vua bat dau mot lan do
            begin
                scan_select <= ~scan_select; //Lan sau doi sang kenh kia
            end
            if (~adc_enable) //Tat lay mau: bo dinh thoi dung o 0
            begin
                sample_timer <= 16'd0; //Giu bo dem o 0
                sample_start <= 1'b0; //Khong phat lenh lay mau
            end
            else if (sample_timer >= effective_sample_divider - 16'd1) //Het chu ky lay mau
            begin
                sample_timer <= 16'd0; //Dem lai tu dau
                sample_start <= 1'b1; //Phat xung bat dau chuyen doi
            end
            else //Chua het chu ky lay mau
            begin
                sample_timer <= sample_timer + 16'd1; //Dem tiep
                sample_start <= 1'b0; //Khong phat lenh lay mau
            end

            if (spi_done) //Co ket qua chuyen doi moi
            begin
                adc_raw_sample <= spi_sample; //Luu gia tri
                adc_raw_channel <= spi_channel; //Luu kenh
                new_raw_sample <= 1'b1; //Bat co mau tho moi
            end
            else if (read_raw_sample_effect) //Nios II doc ADC_RAW_SAMPLE
            begin
                new_raw_sample <= 1'b0; //Xoa co mau tho moi
            end

            if (average_valid) //Co gia tri trung binh moi
            begin
                adc_average <= average_value; //Luu gia tri
                new_average <= 1'b1; //Bat co trung binh moi
            end
            else if (read_average_effect) //Nios II doc ADC_AVERAGE
            begin
                new_average <= 1'b0; //Xoa co trung binh moi
            end
            interrupt_status <= (interrupt_status & ~interrupt_clear_mask) | interrupt_set_mask; //Xoa cac bit duoc ghi 1, roi bat cac bit co su kien moi
            fifo_half_full_previous <= fifo_half_full; //Luu de phat hien canh len o chu ky sau
            read_second_cycle <= read_strobe ? ~read_second_cycle : 1'b0; //Dao trang thai moi chu ky dang doc, het doc thi ve 0
        end
    end
    ltc2308_spi_controller adc_controller( // Bo dieu khien SPI cho LTC2308
        .iClock (iClock), //Clock chung
        .iReset_n (iReset_n), //Reset chung
        .iStart (sample_start), //Bat dau chuyen doi theo bo dinh thoi lay mau
        .iChannel (requested_channel), //Kenh cua luot nay
        .iADC_SDO (iADC_SDO), //Noi thang ra chan SDO cua LTC2308
        .oADC_CONVST (oADC_CONVST), //Noi thang ra chan CONVST
        .oADC_SCK (oADC_SCK), //Noi thang ra chan SCK
        .oADC_SDI (oADC_SDI), //Noi thang ra chan SDI
        .oSample (spi_sample), //Gia tri 12 bit vua doc
        .oChannel (spi_channel), //Kenh cua gia tri vua doc
        .oDone (spi_done), //Xung bao xong
        .oBusy (spi_busy) //Dang chuyen doi
    );

    averager sample_averager( //Bo lay trung binh 2^N mau
        .iClock (iClock), //Clock chung
        .iReset_n (iReset_n), //Reset chung
        .iClear (averager_clear_pulse), //Bat dau lai khi doi cau hinh
        .iExponent (average_exponent), //So mu N tu ADC_CONFIG
        .iValid (average_sample_valid), //Chi nhan mau cua kenh thu nhat
        .iSample (spi_sample), //Gia tri mau
        .oAverage (average_value), //Gia tri trung binh
        .oAverageValid (average_valid) //Xung bao co gia tri trung binh moi
    );

    synchronous_fifo sample_fifo( // FIFO 256 phan tu luu gia tri trung binh
        .iClock (iClock), //Clock chung
        .iReset_n (iReset_n), //Reset chung
        .iWriteEnable (average_valid), //Moi gia tri trung binh moi deu ghi vao FIFO
        .iWriteData ({adc_raw_channel, average_value}), //Bit 14:12 kenh, bit 11:0 gia tri
        .iReadEnable (read_fifo_effect), //Lay mot phan tu ra moi lan Nios II doc FIFO_DATA
        .oReadData (fifo_read_data), //Phan tu cu nhat
        .oCount (fifo_count), //So phan tu
        .oEmpty (fifo_empty), //Co rong
        .oHalfFull (fifo_half_full), //Co day mot nua
        .oFull (fifo_full) //Co day
    );
    sample_dma_writer dma_writer( //DMA: ghi moi mau tho thang vao bo nho
        .iClock (iClock), //Clock chung
        .iReset_n (iReset_n), //Reset chung
        .iEnable (dma_enable), //Bat tat tu DMA_CONTROL
        .iBaseAddress (dma_base_address), //Dia chi dau vung nho
        .iLengthWords (dma_length), //Do dai vung nho
        .iSampleValid (dma_sample_valid), //Mau tho, hoac mau micro da loc
        .iSampleChannel (dma_sample_channel), //Kenh cua mau
        .iSample (dma_sample), //Gia tri mau
        .oMasterAddress (oMasterAddress), //Noi thang ra bus
        .oMasterWrite_n (oMasterWrite_n), //Noi thang ra bus
        .oMasterWriteData (oMasterWriteData), //Noi thang ra bus
        .iMasterWaitRequest (iMasterWaitRequest), //Tu bus ve
        .oWordIndex (dma_word_index), //Vi tri sap ghi
        .oHalfEvent (dma_half_event), //Xong nua dau
        .oFullEvent (dma_full_event), //Xong nua sau
        .oLostCount (dma_lost_count) //So mau mat
    );
    monitoring_unit monitor( //PI phan cung, micro, dong dien dong co
        .iClock (iClock), //Clock chung
        .iReset_n (iReset_n), //Reset chung
        .iWriteStrobe (write_strobe), //Nios II dang ghi
        .iAddress (iAddress), //Dia chi thanh ghi
        .iWriteData (iWriteData), //Du lieu ghi
        .oReadData (monitor_read_data), //Du lieu doc cua thanh ghi moi
        .oControlBits (monitor_control_bits), //CONTROL bit 8:5
        .oThirdConfig (monitor_third_config), //ADC_CONFIG bit 14:11
        .iSampleStart (sample_start), //Bat dau 1 lan do
        .iScanEnable (scan_enable), //Dang doc luan phien
        .iScanSelect (scan_select), //Luot nao
        .iFirstChannel (adc_channel), //Kenh vong dieu khien
        .iSecondChannel (second_channel), //Kenh micro
        .oFirstSlotChannel (first_slot_channel), //Kenh do o luot thu nhat
        .iSampleDone (spi_done), //Co mau moi
        .iSampleChannel (spi_channel), //Kenh cua mau
        .iSample (spi_sample), //Gia tri mau
        .iAverageClear (averager_clear_pulse), //Bat dau lai trung binh
        .iAverageExponent (average_exponent), //So mau trung binh
        .iMeasured (adc_average), //Dien ap vong dieu khien
        .iAdcEnable (adc_enable), //ADC dang bat
        .iMaximumDuty (pwm_period[0]), //Chu ky PWM kenh 0
        .iFault (fault), //Dang co loi
        .iFaultClear (fault_clear_pulse), //Xoa loi
        .oDmaSampleValid (dma_sample_valid), //Mau cho DMA
        .oDmaSampleChannel (dma_sample_channel), //Kenh cua mau cho DMA
        .oDmaSample (dma_sample), //Gia tri mau cho DMA
        .oPiEnable (pi_enable), //Dung PI phan cung
        .oPiDuty (pi_duty), //Duty cua PI phan cung
        .oFaultRequest (monitor_fault_request), //Yeu cau bao loi
        .oFaultSources (monitor_fault_sources) //Nguon loi moi
    );
    fault_controller fault_monitor( //Bo so sanh nguong va chot loi
        .iClock (iClock), //Clock chung
        .iReset_n (iReset_n), //Reset chung
        .iAverageValid (average_valid), //So sanh moi khi co gia tri trung binh moi
        .iAverage (average_value), //Gia tri can so sanh
        .iThresholdHigh (threshold_high), //Nguong tren tu thanh ghi
        .iThresholdLow (threshold_low), //Nguong duoi tu thanh ghi
        .iSoftwareFault (software_fault_pulse || monitor_fault_request), //Loi phan mem tu CONTROL bit 3, hoac loi tu monitoring_unit
        .iClear (fault_clear_pulse), //Xung xoa loi tu CONTROL bit 4
        .iTimestamp (timestamp), //Thoi gian de ghi lai luc loi
        .oFault (fault), //Dang co loi
        .oFaultHigh (fault_high), //Co loi vuot nguong tren
        .oFaultLow (fault_low), //Co loi duoi nguong duoi
        .oFaultSoftware (fault_software), //Co loi phan mem
        .oFaultTime (fault_time), //Thoi diem loi dau tien
        .oFaultValue (fault_value), //Gia tri luc loi dau tien
        .oFaultEvent (fault_event) //Xung bao bat dau loi
    );
    genvar pwm_index; //Bien chay cho vong lap tao 4 kenh PWM
    generate //Bat dau vung tao phan cung lap lai
        for (pwm_index=0; pwm_index<4; pwm_index=pwm_index + 1) //Tao 4 bo pwm_generator giong nhau
        begin : pwm_channel //Ten khoi bat buoc, ModelSim goi la pwm_channel[0] den pwm_channel[3]
            pwm_generator pwm_generator_instance( //Mot kenh PWM
                .iClock (iClock), //Clock chung
                .iReset_n (iReset_n), //Reset chung
                .iEnable (pwm_enable), //Ca 4 kenh cung bat tat
                .iPeriod (pwm_period[pwm_index]), //Chu ky cua kenh tuong ung
                .iDuty ((pwm_index == 0) ? active_duty : pwm_duty[pwm_index]), //Kenh 0 co the lay duty tu PI phan cung
                .iForceOff (force_off), //Ca 4 kenh cung bi cat khi co loi
                .oPwm (oPwm[pwm_index]) //Ngo ra cua kenh tuong ung
            );
        end
    endgenerate
    
    always @(posedge iClock, negedge iReset_n) //Khoi tra du lieu doc ve Avalon
    begin
        if (~iReset_n) //Reset: du lieu doc ve 0
        begin
            oReadData <= 32'd0; //Xoa du lieu doc
        end
        else if (read_strobe) //Chi cap nhat khi co lenh doc
        begin
            case (iAddress) //Chon du lieu theo dia chi
                ADDRESS_CONTROL: oReadData <= {23'd0, monitor_control_bits, 2'd0, failsafe_enable, pwm_enable, adc_enable}; //Bit 8 bo loc, bit 7 qua dong, bit 6 nhan ra am, bit 5 PI phan cung; bit 3, 4 luon doc ra 0
                ADDRESS_ADC_CONFIG: oReadData <= {17'd0, monitor_third_config, second_channel, scan_enable, average_exponent, 1'b0, adc_channel}; //Bit 14:12 kenh thu ba, bit 11 bat kenh thu ba, con lai nhu cu
                ADDRESS_SAMPLE_DIVIDER: oReadData <= {16'd0, sample_divider}; //16 bit thap
                ADDRESS_STATUS: oReadData <= {19'd0, monitor_fault_sources, fault_software && (monitor_fault_sources == 3'd0), fault_low, fault_high, fault, fifo_full, fifo_half_full, fifo_empty, new_average, new_raw_sample, spi_busy}; //Bit 12 qua dong, bit 11 nhan ra am, bit 10 mat dieu khien, bit 9 den 0 nhu cu
                ADDRESS_ADC_RAW_SAMPLE: oReadData <= {17'd0, adc_raw_channel, adc_raw_sample}; //Bit 14:12 kenh, bit 11:0 gia tri
                ADDRESS_ADC_AVERAGE: oReadData <= {20'd0, adc_average}; //12 bit thap
                ADDRESS_FIFO_DATA: oReadData <= {17'd0, fifo_read_data}; //Phan tu cu nhat, lay ra o chu ky thu hai
                ADDRESS_FIFO_COUNT: oReadData <= {23'd0, fifo_count}; //9 bit thap, tu 0 den 256
                ADDRESS_THRESHOLD_HIGH: oReadData <= {20'd0, threshold_high}; //12 bit thap
                ADDRESS_THRESHOLD_LOW: oReadData <= {20'd0, threshold_low}; //12 bit thap
                ADDRESS_FAULT_TIME: oReadData <= fault_time; //Du 32 bit
                ADDRESS_FAULT_VALUE: oReadData <= {20'd0, fault_value}; //12 bit thap
                ADDRESS_INTERRUPT_ENABLE: oReadData <= {27'd0, interrupt_enable}; //5 bit thap
                ADDRESS_INTERRUPT_STATUS: oReadData <= {27'd0, interrupt_status}; //5 bit thap
                ADDRESS_TIMESTAMP: oReadData <= timestamp; //Du 32 bit
                5'h10: oReadData <= {16'd0, pwm_period[0]}; //PWM_PERIOD_0
                5'h11: oReadData <= {16'd0, active_duty}; //PWM_DUTY_0, tra ve duty cua PI phan cung neu dang bat
                5'h12: oReadData <= {16'd0, pwm_period[1]}; //PWM_PERIOD_1
                5'h13: oReadData <= {16'd0, pwm_duty[1]}; //PWM_DUTY_1
                5'h14: oReadData <= {16'd0, pwm_period[2]}; //PWM_PERIOD_2
                5'h15: oReadData <= {16'd0, pwm_duty[2]}; //PWM_DUTY_2
                5'h16: oReadData <= {16'd0, pwm_period[3]}; //PWM_PERIOD_3
                5'h17: oReadData <= {16'd0, pwm_duty[3]}; //PWM_DUTY_3
                ADDRESS_DMA_CONTROL: oReadData <= {31'd0, dma_enable}; //Bit 0
                ADDRESS_DMA_BASE_ADDRESS: oReadData <= dma_base_address; //Du 32 bit
                ADDRESS_DMA_LENGTH: oReadData <= {16'd0, dma_length}; //16 bit thap
                ADDRESS_DMA_WORD_INDEX: oReadData <= {16'd0, dma_word_index}; //16 bit thap
                ADDRESS_DMA_LOST_COUNT: oReadData <= dma_lost_count; //Du 32 bit
                default: oReadData <= monitor_read_data; //Thanh ghi cua monitoring_unit, dia chi du tru doc ra 0
            endcase
        end
    end
endmodule
