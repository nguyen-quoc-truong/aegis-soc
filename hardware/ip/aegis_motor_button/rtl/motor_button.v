//Nut nhan MKE-M02: loc rung, bao cho Nios II, va tu cat PWM dong co bang phan cung khi nhan luc dong co dang chay
module motor_button(
    input iClock, //Clock 50 MHz
    input iReset_n, //Reset muc thap, bat dong bo
    input iButton, //Chan tin hieu cua nut nhan, chua dong bo
    input iPwm, //PWM dong co tu IP
    output oPwm, //PWM dong co dua ra chan GPIO_1
    output oKey_n //Bang 0 khi dang nhan, giong cac nut KEY tren board
);
    parameter DEBOUNCE_CYCLES = 1000000; //Muc phai dung yen 20 ms moi tin
    parameter IDLE_CYCLES = 7500; //PWM bang 0 suot 3 chu ky PWM la dong co da duoc tat

    reg [1:0] button_synchronizer; //Dong bo tin hieu ngoai vao clock he thong
    reg [19:0] debounce_counter; //So chu ky muc moi da dung yen
    reg ready; //Bang 1: da biet muc luc khong nhan
    reg idle_level; //Muc luc khong nhan, tu do sau reset nen dung duoc ca 2 loai nut
    reg level; //Muc da loc rung
    reg pressed_previous; //Trang thai nhan o chu ky truoc
    reg [12:0] idle_counter; //So chu ky PWM da bang 0
    reg stop; //Bang 1: dang cat PWM dong co

    wire button = button_synchronizer[1]; //Tin hieu da dong bo
    wire pressed = ready && (level != idle_level); //Dang nhan
    wire motor_running = (idle_counter != IDLE_CYCLES); //PWM vua co muc 1 gan day

    assign oPwm = iPwm && ~stop; //Dang cat thi luon bang 0, khong can CPU
    assign oKey_n = ~pressed; //Dao lai cho giong KEY

    always @(posedge iClock, negedge iReset_n) //Khoi 1: dong bo va loc rung
    begin
        if (~iReset_n) //Reset
        begin
            button_synchronizer <= 2'b11; //Nhu khong nhan
            debounce_counter <= 20'd0; //Dem lai
            ready <= 1'b0; //Chua biet muc luc khong nhan
            idle_level <= 1'b1; //Tam thoi
            level <= 1'b1; //Tam thoi
        end
        else
        begin
            button_synchronizer <= {button_synchronizer[0], iButton}; //Qua 2 flip-flop
            if (ready && button == level) //Khong doi, hoac chi la rung
            begin
                debounce_counter <= 20'd0; //Dem lai tu dau
            end
            else if (debounce_counter != DEBOUNCE_CYCLES - 1) //Chua du 20 ms
            begin
                debounce_counter <= debounce_counter + 1'b1; //Dem tiep
            end
            else
            begin
                debounce_counter <= 20'd0; //San sang cho lan sau
                level <= button; //Chap nhan muc moi
                if (~ready) //Lan dau sau reset
                begin
                    idle_level <= button; //Luc nay chua ai nhan nut
                    ready <= 1'b1; //Tu gio bat dau nhan ra nut nhan
                end
            end
        end
    end

    always @(posedge iClock, negedge iReset_n) //Khoi 2: cat PWM
    begin
        if (~iReset_n) //Reset
        begin
            pressed_previous <= 1'b0; //Chua nhan
            idle_counter <= IDLE_CYCLES; //Dong co dang dung
            stop <= 1'b0; //Khong cat
        end
        else
        begin
            pressed_previous <= pressed; //Nho de tim canh len
            if (iPwm) //PWM dang o muc 1
            begin
                idle_counter <= 13'd0; //Dong co dang chay
            end
            else if (motor_running) //PWM dang o muc 0
            begin
                idle_counter <= idle_counter + 1'b1; //Dem tiep
            end
            if (pressed && ~pressed_previous && motor_running) //Vua nhan luc dong co dang chay
            begin
                stop <= 1'b1; //Cat ngay
            end
            else if (~motor_running) //CPU da dua duty ve 0
            begin
                stop <= 1'b0; //Cho phep chay lai o lan nhan sau
            end
        end
    end
endmodule
