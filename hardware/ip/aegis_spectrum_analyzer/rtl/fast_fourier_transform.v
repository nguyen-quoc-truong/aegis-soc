//Bien doi Fourier nhanh 1024 diem, tu tru muc mot chieu, nhan cua so Hann va tinh bien do cua 512 tan so
module fast_fourier_transform(
    input iClock, //Clock 50 MHz
    input iReset_n, //Reset muc thap, bat dong bo
    input iSampleWrite, //Bang 1: ghi 1 mau vao bo nho mau
    input [9:0] iSampleIndex, //So thu tu mau, 0 la mau cu nhat
    input [11:0] iSample, //Gia tri mau, mV
    input iStart, //Xung 1 chu ky: bat dau tinh
    output oBusy, //Bang 1: dang tinh
    input [8:0] iResultIndex, //Tan so can doc, 0 den 511
    output reg [15:0] oResult, //Bien do cua tan so do, mV nhan 16, co sau 1 chu ky
    output reg [31:0] oCycleCount //So chu ky clock cua lan tinh gan nhat
);
    localparam STATE_IDLE = 4'd0; //Cho lenh
    localparam STATE_SUM = 4'd1; //Cong 1024 mau de tim muc mot chieu
    localparam STATE_LOAD_READ = 4'd2; //Doc 1 mau va gia tri cua so
    localparam STATE_LOAD_MULTIPLY = 4'd3; //Nhan mau voi cua so
    localparam STATE_LOAD_WRITE = 4'd4; //Ghi vao bo nho lam viec theo thu tu dao bit
    localparam STATE_READ = 4'd5; //Doc 2 so phuc cua 1 phep canh buom
    localparam STATE_MULTIPLY = 4'd6; //Nhan so phuc duoi voi he so quay
    localparam STATE_ADD = 4'd7; //Cong 2 tich
    localparam STATE_WRITE = 4'd8; //Ghi tong va hieu ve cho cu
    localparam STATE_POWER_READ = 4'd9; //Doc ket qua cua 1 tan so
    localparam STATE_POWER_SQUARE = 4'd10; //Binh phuong phan thuc va phan ao
    localparam STATE_POWER_SUM = 4'd11; //Cong lai
    localparam STATE_ROOT = 4'd12; //Khai can, moi chu ky 1 bit
    localparam STATE_STORE = 4'd13; //Luu bien do

    reg [3:0] state; //Buoc dang chay
    reg [10:0] counter; //Dem mau hoac dem tan so
    reg [3:0] stage; //Tang dang tinh, 0 den 9
    reg [8:0] butterfly; //Phep canh buom dang tinh, 0 den 511
    reg sum_valid; //Bang 1: sample_value co mau cua chu ky truoc
    reg [21:0] sample_sum; //Tong 1024 mau
    reg [11:0] offset; //Muc mot chieu

    reg [11:0] sample_memory [0:1023]; //Bo nho mau
    reg [11:0] sample_value; //Mau vua doc
    reg [47:0] work_memory [0:1023]; //Bo nho lam viec: bit 47:24 phan thuc, bit 23:0 phan ao
    reg [47:0] top_value; //So phuc o cong A
    reg [47:0] bottom_value; //So phuc o cong B
    reg [15:0] result_memory [0:511]; //Bien do cua 512 tan so

    reg signed [47:0] product_0; //4 bo nhan dung chung cho cua so, canh buom va binh phuong
    reg signed [47:0] product_1;
    reg signed [47:0] product_2;
    reg signed [47:0] product_3;
    reg signed [23:0] rotated_real; //Tich cua so duoi voi he so quay, phan thuc
    reg signed [23:0] rotated_imaginary; //Phan ao
    reg [47:0] remainder; //Phan con lai khi khai can
    reg [47:0] root; //Ket qua khai can
    reg [47:0] root_bit; //Bit dang thu

    //Dia chi cua phep canh buom: chen bit 0 vao vi tri stage
    wire [9:0] half_size = 10'd1 << stage; //Khoang cach giua 2 so phuc
    wire [9:0] low_part = {1'b0, butterfly} & (half_size - 10'd1); //Vi tri trong nhom
    wire [9:0] high_part = {1'b0, butterfly} >> stage; //So thu tu nhom
    wire [9:0] top_index = ((high_part << stage) << 1) | low_part; //So phuc tren
    wire [9:0] bottom_index = top_index | half_size; //So phuc duoi
    wire [8:0] twiddle_index = low_part[8:0] << (4'd9 - stage); //He so quay

    wire [9:0] reversed_index = {counter[0], counter[1], counter[2], counter[3], counter[4], counter[5], counter[6], counter[7], counter[8], counter[9]}; //Dao thu tu 10 bit
    wire butterfly_state = (state == STATE_READ) || (state == STATE_MULTIPLY) || (state == STATE_ADD) || (state == STATE_WRITE); //Dang tinh canh buom
    wire signed [17:0] cosine; //Tu bang
    wire signed [17:0] sine; //Tu bang

    twiddle_table table_instance( //Bang sin cos dung chung cho cua so va he so quay
        .iClock (iClock), //Clock chung
        .iIndex (butterfly_state ? twiddle_index : counter[8:0]), //Goc can tra
        .oCosine (cosine), //cos
        .oSine (sine) //sin
    );

    wire signed [23:0] top_real = top_value[47:24]; //Tach phan thuc
    wire signed [23:0] top_imaginary = top_value[23:0]; //Tach phan ao
    wire signed [23:0] bottom_real = bottom_value[47:24]; //Tach phan thuc
    wire signed [23:0] bottom_imaginary = bottom_value[23:0]; //Tach phan ao

    wire signed [17:0] window_cosine = counter[9] ? -cosine : cosine; //cos(2 x pi x n / 1024) cho ca 1024 mau
    wire signed [18:0] window_double = 19'sd65536 - window_cosine; //Cua so Hann = (1 - cos) / 2, o day chua chia 2
    wire signed [12:0] centered_sample = $signed({1'b0, sample_value}) - $signed({1'b0, offset}); //Bo muc mot chieu

    wire load_state = (state == STATE_LOAD_MULTIPLY); //Chon thua so theo buoc
    wire square_state = (state == STATE_POWER_SQUARE);
    wire signed [23:0] factor_0a = load_state ? {{11{centered_sample[12]}}, centered_sample} : (square_state ? top_real : bottom_real);
    wire signed [23:0] factor_0b = load_state ? {{5{window_double[18]}}, window_double} : (square_state ? top_real : {{6{cosine[17]}}, cosine});
    wire signed [23:0] factor_1a = square_state ? top_imaginary : bottom_imaginary;
    wire signed [23:0] factor_1b = square_state ? top_imaginary : {{6{sine[17]}}, sine};

    wire signed [47:0] windowed_sample = product_0 >>> 7; //Mau x cua so, giu 10 bit sau dau phay
    wire signed [47:0] rotated_real_sum = product_0 + product_1 + 48'sd32768; //br x cos + bi x sin, cong 0,5 de lam tron
    wire signed [47:0] rotated_imaginary_sum = product_2 - product_3 + 48'sd32768; //bi x cos - br x sin
    wire signed [24:0] sum_real = top_real + rotated_real; //Tong, them 1 bit de khong tran
    wire signed [24:0] sum_imaginary = top_imaginary + rotated_imaginary;
    wire signed [24:0] difference_real = top_real - rotated_real; //Hieu
    wire signed [24:0] difference_imaginary = top_imaginary - rotated_imaginary;

    wire write_top = (state == STATE_LOAD_WRITE) || (state == STATE_WRITE); //Ghi o cong A
    wire write_bottom = (state == STATE_WRITE); //Ghi o cong B
    wire [9:0] address_top = butterfly_state ? top_index : ((state == STATE_LOAD_WRITE) ? reversed_index : counter[9:0]); //Dia chi cong A
    wire [47:0] data_top = (state == STATE_LOAD_WRITE) ? {windowed_sample[23:0], 24'd0} : {sum_real[24:1], sum_imaginary[24:1]}; //Chia 2 sau moi tang de khong tran
    wire [47:0] data_bottom = {difference_real[24:1], difference_imaginary[24:1]};

    assign oBusy = (state != STATE_IDLE); //Dang tinh

    always @(posedge iClock) //Bo nho mau: CPU ghi, mach FFT doc
    begin
        if (iSampleWrite)
        begin
            sample_memory[iSampleIndex] <= iSample; //Ghi mau
        end
        sample_value <= sample_memory[counter[9:0]]; //Doc mau
    end

    always @(posedge iClock) //Bo nho lam viec, cong A
    begin
        if (write_top)
        begin
            work_memory[address_top] <= data_top; //Ghi
            top_value <= data_top; //Mau viet chuan de Quartus dung khoi nho M10K 2 cong
        end
        else
        begin
            top_value <= work_memory[address_top]; //Doc
        end
    end

    always @(posedge iClock) //Bo nho lam viec, cong B
    begin
        if (write_bottom)
        begin
            work_memory[bottom_index] <= data_bottom; //Ghi
            bottom_value <= data_bottom; //Mau viet chuan
        end
        else
        begin
            bottom_value <= work_memory[bottom_index]; //Doc
        end
    end

    always @(posedge iClock) //Bo nho ket qua: mach FFT ghi, CPU doc
    begin
        if (state == STATE_STORE)
        begin
            result_memory[counter[8:0]] <= root[19:4]; //mV nhan 16
        end
        oResult <= result_memory[iResultIndex]; //Doc
    end

    always @(posedge iClock) //4 bo nhan, luon chay, buoc nao can thi dung ket qua
    begin
        product_0 <= factor_0a * factor_0b; //br x cos, mau x cua so, hoac re x re
        product_1 <= factor_1a * factor_1b; //bi x sin, hoac im x im
        product_2 <= bottom_imaginary * cosine; //bi x cos
        product_3 <= bottom_real * sine; //br x sin
    end

    always @(posedge iClock, negedge iReset_n) //Thu tu cac buoc
    begin
        if (~iReset_n) //Reset
        begin
            state <= STATE_IDLE; //Cho lenh
            counter <= 11'd0; //Xoa
            stage <= 4'd0; //Xoa
            butterfly <= 9'd0; //Xoa
            sum_valid <= 1'b0; //Xoa
            sample_sum <= 22'd0; //Xoa
            offset <= 12'd0; //Xoa
            rotated_real <= 24'sd0; //Xoa
            rotated_imaginary <= 24'sd0; //Xoa
            remainder <= 48'd0; //Xoa
            root <= 48'd0; //Xoa
            root_bit <= 48'd0; //Xoa
            oCycleCount <= 32'd0; //Chua tinh lan nao
        end
        else
        begin
            if (state != STATE_IDLE)
            begin
                oCycleCount <= oCycleCount + 32'd1; //Dem thoi gian tinh
            end
            case (state)
                STATE_IDLE:
                begin
                    if (iStart) //Co lenh
                    begin
                        counter <= 11'd0; //Mau dau tien
                        sample_sum <= 22'd0; //Tong moi
                        sum_valid <= 1'b0; //Chua co mau nao doc ra
                        oCycleCount <= 32'd0; //Dem lai
                        state <= STATE_SUM; //Bat dau
                    end
                end
                STATE_SUM: //Moi chu ky 1 mau, du lieu ra cham 1 chu ky
                begin
                    sum_valid <= ~counter[10]; //Chu ky sau co mau
                    if (sum_valid)
                    begin
                        sample_sum <= sample_sum + {10'd0, sample_value}; //Cong don
                    end
                    if (~counter[10])
                    begin
                        counter <= counter + 11'd1; //Mau ke tiep
                    end
                    else if (~sum_valid) //Da cong du 1024 mau
                    begin
                        offset <= sample_sum[21:10]; //Chia 1024
                        counter <= 11'd0; //Quay lai mau dau
                        state <= STATE_LOAD_READ;
                    end
                end
                STATE_LOAD_READ: //Cho bo nho mau va bang cos
                begin
                    state <= STATE_LOAD_MULTIPLY;
                end
                STATE_LOAD_MULTIPLY:
                begin
                    state <= STATE_LOAD_WRITE;
                end
                STATE_LOAD_WRITE:
                begin
                    counter <= counter + 11'd1; //Mau ke tiep
                    state <= STATE_LOAD_READ;
                    if (counter == 11'd1023) //Da nap het
                    begin
                        stage <= 4'd0; //Tang dau tien
                        butterfly <= 9'd0; //Canh buom dau tien
                        state <= STATE_READ;
                    end
                end
                STATE_READ: //Cho bo nho lam viec va bang sin cos
                begin
                    state <= STATE_MULTIPLY;
                end
                STATE_MULTIPLY:
                begin
                    state <= STATE_ADD;
                end
                STATE_ADD:
                begin
                    rotated_real <= rotated_real_sum[39:16]; //Chia 65536
                    rotated_imaginary <= rotated_imaginary_sum[39:16];
                    state <= STATE_WRITE;
                end
                STATE_WRITE:
                begin
                    butterfly <= butterfly + 9'd1; //Tu quay ve 0 sau 512 lan
                    state <= STATE_READ;
                    if (butterfly == 9'd511) //Het 1 tang
                    begin
                        stage <= stage + 4'd1; //Tang ke tiep
                        if (stage == 4'd9) //Du 10 tang
                        begin
                            counter <= 11'd0; //Tan so dau tien
                            state <= STATE_POWER_READ;
                        end
                    end
                end
                STATE_POWER_READ:
                begin
                    state <= STATE_POWER_SQUARE;
                end
                STATE_POWER_SQUARE:
                begin
                    state <= STATE_POWER_SUM;
                end
                STATE_POWER_SUM:
                begin
                    remainder <= product_0 + product_1; //Phan thuc binh phuong cong phan ao binh phuong
                    root <= 48'd0; //Ket qua ban dau
                    root_bit <= 48'h400000000000; //Bit cao nhat cua luy thua 4
                    state <= STATE_ROOT;
                end
                STATE_ROOT: //Khai can tung bit, 24 chu ky
                begin
                    if (root_bit == 48'd0) //Da thu het
                    begin
                        state <= STATE_STORE;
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
                        root_bit <= root_bit >> 2; //Bit ke tiep
                    end
                end
                STATE_STORE:
                begin
                    counter <= counter + 11'd1; //Tan so ke tiep
                    state <= (counter == 11'd511) ? STATE_IDLE : STATE_POWER_READ; //Du 512 tan so thi xong
                end
                default:
                begin
                    state <= STATE_IDLE; //Khong bao gio toi
                end
            endcase
        end
    end
endmodule
