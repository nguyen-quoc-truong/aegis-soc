`timescale 1ns/1ps
module tb_sample_dma_writer(); //Testbench tu kiem tra cho sample_dma_writer
    localparam CLOCK_PERIOD_NANOSECONDS = 20; //50 MHz
    localparam BASE_ADDRESS = 32'h00020000; //Dia chi dau vung nho gia lap
    localparam LENGTH_WORDS = 8; //Vung nho 8 tu, chua 16 mau
    reg clock; //Clock
    reg reset_n; //Reset
    reg enable; //Bat DMA
    reg [23:0] length_words; //Do dai vung nho
    reg sample_valid; //Co mau moi
    reg [2:0] sample_channel; //Kenh cua mau
    reg [11:0] sample_value; //Gia tri mau
    reg wait_request; //Bus dang ban
    wire [31:0] master_address; //Dia chi DMA ghi
    wire master_write_n; //Lenh ghi
    wire [31:0] master_write_data; //Du lieu ghi
    wire [23:0] word_index; //Vi tri ghi
    wire half_event; //Xong nua dau
    wire full_event; //Xong nua sau
    wire [31:0] lost_count; //So mau mat
    reg [31:0] memory [0:LENGTH_WORDS-1]; //Bo nho gia lap
    integer pass_count; //So phep kiem tra dat
    integer fail_count; //So phep kiem tra khong dat
    integer write_count; //So lan ghi vao bo nho
    integer half_count; //So lan bao xong nua dau
    integer full_count; //So lan bao xong nua sau
    integer address_error_count; //So lan ghi ra ngoai vung nho
    integer index; //Bien chay
    reg [31:0] highest_address; //Dia chi lon nhat DMA da ghi

    sample_dma_writer device_under_test(
        .iClock (clock),
        .iReset_n (reset_n),
        .iEnable (enable),
        .iBaseAddress (BASE_ADDRESS),
        .iLengthWords (length_words),
        .iSampleValid (sample_valid),
        .iSampleChannel (sample_channel),
        .iSample (sample_value),
        .oMasterAddress (master_address),
        .oMasterWrite_n (master_write_n),
        .oMasterWriteData (master_write_data),
        .iMasterWaitRequest (wait_request),
        .oWordIndex (word_index),
        .oHalfEvent (half_event),
        .oFullEvent (full_event),
        .oLostCount (lost_count)
    );
        initial
    begin
        clock = 1'b0;
        forever #(CLOCK_PERIOD_NANOSECONDS/2) clock = ~clock;
    end

    always @(posedge clock) //Bo nho gia lap: nhan du lieu khi bus khong ban
    begin
        if (~master_write_n && ~wait_request)
        begin
            write_count = write_count + 1;
            if (master_address > highest_address)
            begin
                highest_address = master_address;
            end
            if ((master_address < BASE_ADDRESS) || (master_address >= BASE_ADDRESS + 4*length_words))
            begin
                address_error_count = address_error_count + 1;
            end
            else if (master_address < BASE_ADDRESS + 4*LENGTH_WORDS) //Bo nho gia lap chi luu 8 tu dau
            begin
                memory[(master_address - BASE_ADDRESS)/4] = master_write_data;
            end
        end
        if (half_event)
        begin
            half_count = half_count + 1;
        end
        if (full_event)
        begin
            full_count = full_count + 1;
        end
    end

    task check; //So gia tri thuc te voi gia tri dung
        input [8*56-1:0] name;
        input [31:0] actual;
        input [31:0] expected;
        begin
            if (actual === expected)
            begin
                $display("PASS  %0s : %0d", name, actual);
                pass_count = pass_count + 1;
            end
            else
            begin
                $display("FAIL  %0s : got %0d, expected %0d", name, actual, expected);
                fail_count = fail_count + 1;
            end
        end
    endtask

    task send_fast_pair; //Gui 2 mau trong 4 chu ky, de chay nhanh qua vung nho lon
        begin
            @(negedge clock);
            sample_valid = 1'b1;
            @(negedge clock);
            sample_valid = 1'b0;
            @(negedge clock);
            sample_valid = 1'b1;
            @(negedge clock);
            sample_valid = 1'b0;
        end
    endtask

    task send_sample; //Gui 1 mau roi cho 4 chu ky
        input [2:0] channel;
        input [11:0] value;
        begin
            @(negedge clock);
            sample_channel = channel;
            sample_value = value;
            sample_valid = 1'b1;
            @(negedge clock);
            sample_valid = 1'b0;
            repeat (4) @(negedge clock);
        end
    endtask

    task send_pair; //Gui 2 mau lien tiep
        input [2:0] first_channel;
        input [11:0] first_value;
        input [2:0] second_channel;
        input [11:0] second_value;
        begin
            send_sample(first_channel, first_value);
            send_sample(second_channel, second_value);
        end
    endtask
        initial
    begin
        pass_count = 0;
        fail_count = 0;
        write_count = 0;
        half_count = 0;
        full_count = 0;
        address_error_count = 0;
        highest_address = 32'd0;
        reset_n = 1'b0;
        enable = 1'b0;
        length_words = LENGTH_WORDS;
        sample_valid = 1'b0;
        sample_channel = 3'd0;
        sample_value = 12'd0;
        wait_request = 1'b0;
        repeat (3) @(negedge clock);
        reset_n = 1'b1;

        send_pair(3'd0, 12'd100, 3'd0, 12'd200); //TC1: chua bat DMA thi khong ghi
        check("TC1 disabled: no write", write_count, 0);

        enable = 1'b1; //TC2: 2 mau thanh 1 tu
        send_sample(3'd0, 12'd1650);
        check("TC2 one sample: no write yet", write_count, 0);
        send_sample(3'd1, 12'd2500);
        check("TC2 two samples: one write", write_count, 1);
        check("TC2 first sample in low half", memory[0][15:0], {4'd0, 12'd1650});
        check("TC2 second sample and channel in high half", memory[0][31:16], {1'b0, 3'd1, 12'd2500});
        check("TC2 word index", word_index, 1);

        for (index=2; index<8; index=index + 2) //TC3: ghi het vung nho
        begin
            send_pair(3'd0, index, 3'd0, index + 1);
        end
        check("TC3 half event after 4 words", half_count, 1);
        check("TC3 no full event yet", full_count, 0);
        for (index=8; index<16; index=index + 2)
        begin
            send_pair(3'd0, index, 3'd0, index + 1);
        end
        check("TC3 full event after 8 words", full_count, 1);
        check("TC3 last word", memory[7], {16'd15, 16'd14});
        check("TC3 index wraps to 0", word_index, 0);

        send_pair(3'd0, 12'd777, 3'd0, 12'd888); //TC4: vong thu hai ghi de tu dau
        check("TC4 second round overwrites word 0", memory[0], {16'd888, 16'd777});

        wait_request = 1'b1; //TC5: bus ban thi giu nguyen lenh ghi
        send_pair(3'd0, 12'd11, 3'd0, 12'd22);
        check("TC5 write held while waiting", master_write_n, 0);
        check("TC5 address held", master_address, BASE_ADDRESS + 4);
        check("TC5 data held", master_write_data, {16'd22, 16'd11});
        check("TC5 nothing lost yet", lost_count, 0);

        send_pair(3'd0, 12'd33, 3'd0, 12'd44); //TC6: bus ban qua lau thi mat mau va dem lai
        check("TC6 two samples lost", lost_count, 2);
        check("TC6 old data kept", master_write_data, {16'd22, 16'd11});
        wait_request = 1'b0;
        repeat (3) @(negedge clock);
        check("TC6 write finished", memory[1], {16'd22, 16'd11});

        wait_request = 1'b1; //TC7: tat DMA giua luc dang ghi thi van ghi xong
        send_pair(3'd0, 12'd55, 3'd0, 12'd66);
        enable = 1'b0;
        repeat (3) @(negedge clock);
        check("TC7 disabled during write: write held", master_write_n, 0);
        wait_request = 1'b0;
        repeat (4) @(negedge clock);
        check("TC7 write completed", memory[2], {16'd66, 16'd55});
        check("TC7 index back to 0", word_index, 0);

        enable = 1'b1; //TC8: mau le bi bo khi tat DMA
        send_sample(3'd0, 12'd99);
        enable = 1'b0;
        repeat (2) @(negedge clock);
        enable = 1'b1;
        send_pair(3'd0, 12'd1, 3'd0, 12'd2);
        check("TC8 odd sample dropped", memory[0], {16'd2, 16'd1});

        enable = 1'b0; //TC9: do dai 0 thi khong ghi
        repeat (3) @(negedge clock);
        length_words = 24'd0;
        write_count = 0;
        enable = 1'b1;
        send_pair(3'd0, 12'd1, 3'd0, 12'd2);
        check("TC9 zero length: no write", write_count, 0);
        check("TC9 no write outside the buffer", address_error_count, 0);

        enable = 1'b0; //TC10: vung nho dai hon 65535 tu, can cho SDRAM
        repeat (3) @(negedge clock);
        length_words = 24'd70000;
        half_count = 0;
        full_count = 0;
        enable = 1'b1;
        for (index=0; index<69999; index=index + 1)
        begin
            send_fast_pair;
        end
        repeat (4) @(negedge clock);
        check("TC10 index passes 65535", word_index, 69999);
        check("TC10 half event once", half_count, 1);
        check("TC10 no full event yet", full_count, 0);
        send_fast_pair;
        repeat (4) @(negedge clock);
        check("TC10 full event after 70000 words", full_count, 1);
        check("TC10 index wraps to 0", word_index, 0);
        check("TC10 highest address", highest_address, BASE_ADDRESS + 4*69999);
        check("TC10 no write outside the buffer", address_error_count, 0);

        $display("");
        $display("sample_dma_writer: %0d PASS, %0d FAIL", pass_count, fail_count);
        $display("");
        $stop;
    end
endmodule
