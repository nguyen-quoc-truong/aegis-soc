//Bo nhan ra mot tan so bang thuat toan Goertzel, tuc la tinh dung mot diem cua phep bien doi Fourier
module tone_detector(
    input iClock, //Clock 50 MHz
    input iReset_n, //Reset muc thap, bat dong bo
    input iEnable, //Bang 1: do lien tuc
    input iSampleValid, //Xung 1 chu ky: co mau moi cua kenh micro
    input [11:0] iSample, //Gia tri mau, mV
    input signed [15:0] iCoefficient, //2 x cos(2 x pi x tan so x chu ky lay mau), nhan 16384
    input [15:0] iThreshold, //Bien do tu muc nay tro len la co am can tim, mV
    output reg [15:0] oLevel, //Bien do cua tan so can tim, mV
    output reg oLevelValid, //Xung 1 chu ky: co oLevel moi
    output reg oToneDetected //Xung 1 chu ky: am can tim keo dai du lau
);
    parameter BLOCK_BITS = 10; //Moi khoi 1024 mau, khoang 12 ms
    parameter DETECT_BLOCKS = 4; //Phai thay lien tiep 4 khoi, khoang 49 ms

    localparam STATE_COLLECT = 4'd0; //Nhan mau
    localparam STATE_SQUARE_1 = 4'd1; //Tinh previous_1 binh phuong
    localparam STATE_SQUARE_2 = 4'd2; //Tinh previous_2 binh phuong
    localparam STATE_CROSS = 4'd3; //Tinh he so x previous_1 x previous_2
    localparam STATE_POWER = 4'd4; //Cong lai thanh cong suat
    localparam STATE_LIMIT = 4'd5; //Bo so am do lam tron
    localparam STATE_SCALE = 4'd6; //Doi don vi truoc khi khai can
    localparam STATE_ROOT = 4'd7; //Khai can bac hai, moi chu ky 1 bit
    localparam STATE_FINISH = 4'd8; //So voi nguong

    reg [3:0] state; //Buoc dang chay
    reg [BLOCK_BITS-1:0] sample_index; //So thu tu mau trong khoi
    reg [BLOCK_BITS+11:0] sample_sum; //Tong cac mau, de tinh muc mot chieu
    reg [11:0] offset; //Muc mot chieu cua khoi truoc, micro co san khoang 1650 mV
    reg signed [31:0] previous_1; //Trang thai Goertzel lan truoc
    reg signed [31:0] previous_2; //Trang thai Goertzel lan truoc nua
    reg signed [31:0] rotated_held; //Giu lai he so x previous_1 de mach nhan kip chay o 50 MHz
    reg signed [63:0] product; //Ket qua nhan cua chu ky truoc
    reg signed [63:0] accumulator; //Cong suat dang cong don
    reg [23:0] remainder; //Phan con lai khi khai can
    reg [23:0] root; //Ket qua khai can
    reg [23:0] root_bit; //Bit dang thu
    reg [7:0] detect_counter; //So khoi lien tiep co am can tim

    wire signed [31:0] centered_sample = ($signed({1'b0, iSample}) - $signed({1'b0, offset})) <<< 4; //Bo muc mot chieu, nhan 16 de giu phan le
    wire signed [47:0] coefficient_product = iCoefficient * previous_1; //He so x trang thai
    wire signed [31:0] rotated = coefficient_product >>> 14; //Chia lai 16384
    wire signed [31:0] multiplier_a = (state == STATE_SQUARE_1) ? previous_1 : previous_2; //Dung chung 1 bo nhan cho 3 phep tinh
    wire signed [31:0] multiplier_b = (state == STATE_SQUARE_1) ? previous_1 : (state == STATE_SQUARE_2) ? previous_2 : rotated_held; //Thua so thu hai
    wire last_sample = (sample_index == {BLOCK_BITS{1'b1}}); //Mau cuoi cua khoi
    wire [BLOCK_BITS+11:0] sample_sum_next = sample_sum + iSample; //Tong tinh ca mau nay

    always @(posedge iClock, negedge iReset_n)
    begin
        if (~iReset_n) //Reset: xoa het
        begin
            state <= STATE_COLLECT; //Cho mau
            sample_index <= {BLOCK_BITS{1'b0}}; //Mau dau tien
            sample_sum <= {(BLOCK_BITS+12){1'b0}}; //Tong bang 0
            offset <= 12'd1650; //Doan truoc muc giua cua micro
            previous_1 <= 32'sd0; //Xoa trang thai
            previous_2 <= 32'sd0; //Xoa trang thai
            rotated_held <= 32'sd0; //Xoa
            product <= 64'sd0; //Xoa
            accumulator <= 64'sd0; //Xoa cong suat
            remainder <= 24'd0; //Xoa
            root <= 24'd0; //Xoa
            root_bit <= 24'd0; //Xoa
            detect_counter <= 8'd0; //Chua thay am nao
            oLevel <= 16'd0; //Bien do 0
            oLevelValid <= 1'b0; //Chua co ket qua
            oToneDetected <= 1'b0; //Khong bao
        end
        else if (~iEnable) //Tat: bo khoi dang do
        begin
            state <= STATE_COLLECT; //Cho mau
            sample_index <= {BLOCK_BITS{1'b0}}; //Mau dau tien
            sample_sum <= {(BLOCK_BITS+12){1'b0}}; //Tong bang 0
            previous_1 <= 32'sd0; //Xoa trang thai
            previous_2 <= 32'sd0; //Xoa trang thai
            detect_counter <= 8'd0; //Dem lai
            oLevel <= 16'd0; //Bien do 0
            oLevelValid <= 1'b0; //Khong co ket qua
            oToneDetected <= 1'b0; //Khong bao
        end
        else
        begin
            oLevelValid <= 1'b0; //Xung chi dai 1 chu ky
            oToneDetected <= 1'b0; //Xung chi dai 1 chu ky
            case (state)
                STATE_COLLECT: //Moi mau: s = x + he so x s1 - s2
                begin
                    if (iSampleValid) //Co mau moi
                    begin
                        previous_1 <= centered_sample + rotated - previous_2; //Trang thai moi
                        previous_2 <= previous_1; //Lui 1 buoc
                        sample_index <= sample_index + 1'b1; //Tu quay ve 0 khi het khoi
                        sample_sum <= sample_sum_next; //Cong don
                        if (last_sample) //Du 1024 mau
                        begin
                            offset <= sample_sum_next[BLOCK_BITS+11:BLOCK_BITS]; //Trung binh cua khoi nay dung cho khoi sau
                            sample_sum <= {(BLOCK_BITS+12){1'b0}}; //Tinh lai tu dau
                            state <= STATE_SQUARE_1; //Bat dau tinh cong suat
                        end
                    end
                end
                STATE_SQUARE_1: //Cong suat = s1 x s1 + s2 x s2 - he so x s1 x s2, moi chu ky 1 phep nhan
                begin
                    product <= multiplier_a * multiplier_b; //s1 x s1
                    rotated_held <= rotated; //He so x s1, dung cho buoc CROSS
                    state <= STATE_SQUARE_2; //Buoc ke tiep
                end
                STATE_SQUARE_2:
                begin
                    accumulator <= product; //Lay s1 x s1
                    product <= multiplier_a * multiplier_b; //s2 x s2
                    state <= STATE_CROSS; //Buoc ke tiep
                end
                STATE_CROSS:
                begin
                    accumulator <= accumulator + product; //Cong s2 x s2
                    product <= multiplier_a * multiplier_b; //He so x s1 x s2
                    state <= STATE_POWER; //Buoc ke tiep
                end
                STATE_POWER:
                begin
                    accumulator <= accumulator - product; //Tru he so x s1 x s2
                    state <= STATE_LIMIT; //Buoc ke tiep
                end
                STATE_LIMIT: //Sai so lam tron co the cho ra so am rat nho
                begin
                    if (accumulator < 0) //So am
                    begin
                        accumulator <= 64'sd0; //Coi nhu bang 0
                    end
                    state <= STATE_SCALE; //Buoc ke tiep
                end
                STATE_SCALE: //Bien do = 2 x can(cong suat) / so mau, nen chia truoc cho (so mau / 2) binh phuong va 16 binh phuong
                begin
                    remainder <= accumulator >>> (2*BLOCK_BITS - 2 + 8); //Vua 24 bit
                    root <= 24'd0; //Ket qua ban dau
                    root_bit <= 24'h400000; //Bit cao nhat cua luy thua 4
                    previous_1 <= 32'sd0; //San sang cho khoi sau
                    previous_2 <= 32'sd0; //San sang cho khoi sau
                    state <= STATE_ROOT; //Khai can
                end
                STATE_ROOT: //Khai can tung bit, 12 chu ky
                begin
                    if (root_bit == 24'd0) //Da thu het cac bit
                    begin
                        state <= STATE_FINISH; //Xong
                    end
                    else
                    begin
                        if (remainder >= root + root_bit) //Bit nay bang 1
                        begin
                            remainder <= remainder - (root + root_bit); //Tru phan da tinh
                            root <= (root >> 1) + root_bit; //Ghi bit 1
                        end
                        else
                        begin
                            root <= root >> 1; //Ghi bit 0
                        end
                        root_bit <= root_bit >> 2; //Sang bit ke tiep
                    end
                end
                STATE_FINISH: //So voi nguong
                begin
                    oLevel <= root[15:0]; //Bien do, mV
                    oLevelValid <= 1'b1; //Bao co ket qua
                    if (root[15:0] < iThreshold) //Khong co am can tim
                    begin
                        detect_counter <= 8'd0; //Dem lai
                    end
                    else if (detect_counter == DETECT_BLOCKS - 1) //Du so khoi lien tiep
                    begin
                        detect_counter <= 8'd0; //Dem lai
                        oToneDetected <= 1'b1; //Bao da nhan ra
                    end
                    else
                    begin
                        detect_counter <= detect_counter + 8'd1; //Them 1 khoi
                    end
                    state <= STATE_COLLECT; //Nhan khoi moi
                end
                default: //Khong bao gio toi day
                begin
                    state <= STATE_COLLECT; //Quay ve cho an toan
                end
            endcase
        end
    end
endmodule
