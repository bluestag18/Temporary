module tft_red (
    input clk,          // 100 MHz
    input rst,

    output reg mosi,
    output reg sclk,
    output reg cs,
    output reg dc,
    output reg rst_lcd
);

    localparam integer T_RST_HALF    = 500000;    // 50 ms
    localparam integer T_SLPOUT_WAIT = 1200000;   // 120 ms
    localparam integer T_DISPON_WAIT = 100000;    // 10 ms
    localparam integer N_PIXELS      = 76800;   // reduce for sim
//    reg div;
//    always @(posedge clk) begin
//        if (rst)
//            div <= 0;
//        else
//            div <= div + 1;
//    end
    
//    wire tick = (div == 0);
    wire tick = 1'b1;
    reg [7:0] data;
    reg [3:0] bit_cnt;
    reg       spi_busy;

    reg [7:0] state;
    reg [31:0] delay;
    reg [18:0] pix_cnt;

    // Single always: one driver per reg (FSM + SPI)
    always @(posedge clk) begin
        if (rst) begin
            sclk     <= 0;
            mosi     <= 0;
            cs       <= 1;
            dc       <= 0;
            spi_busy <= 0;
            bit_cnt  <= 0;
            data     <= 0;
            state    <= 0;
            rst_lcd  <= 0;
            delay    <= 0;
            pix_cnt  <= 0;
        end else begin
            if (spi_busy && tick) begin
                sclk <= ~sclk;
            
                if (sclk == 1) begin
                    // falling edge → update data
                    mosi <= data[bit_cnt];
                end else begin
                    // rising edge → sampling happens here
                    if (bit_cnt == 0) begin
                        spi_busy <= 0;
                        cs       <= 1;
                    end else begin
                        bit_cnt <= bit_cnt - 1;
                    end
                end
            end

            if (!spi_busy) begin
                case (state)
                    0: begin
                        rst_lcd <= 0;
                        delay   <= delay + 1;
                        if (delay > T_RST_HALF) begin
                            delay <= 0;
                            state <= 1;
                        end
                    end
                    1: begin
                        rst_lcd <= 1;
                        delay   <= delay + 1;
                        if (delay > T_RST_HALF) begin
                            delay <= 0;
                            state <= 2;
                        end
                    end
                    2: begin
                        data     <= 8'h11;
                        dc       <= 0;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 3;
                    end
                    3: begin
                        delay <= delay + 1;
                        if (delay > T_SLPOUT_WAIT) begin
                            delay <= 0;
                            state <= 4;
                        end
                    end
                    4: begin
                        data     <= 8'h29;
                        dc       <= 0;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 5;
                    end
                    5: begin
                        delay <= delay + 1;
                        if (delay > T_DISPON_WAIT) begin
                            delay <= 0;
                            state <= 6;
                        end
                    end
                    6: begin
                        data     <= 8'h3A;
                        dc       <= 0;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 7;
                    end
                    7: begin
                        data     <= 8'h55;
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 8;
                    end
                    8: begin
                        data     <= 8'h36;
                        dc       <= 0;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 9;
                    end
                    9: begin
                        data     <= 8'h48;
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 10;
                    end
                    10: begin
                        data     <= 8'h2A;
                        dc       <= 0;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 11;
                    end
                    11: begin
                        data     <= 8'h00;
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 12;
                    end
                    12: begin
                        data     <= 8'h00;
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 13;
                    end
                    13: begin
                        data     <= 8'h00;
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 14;
                    end
                    14: begin
                        data     <= 8'hEF;
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 15;
                    end
                    15: begin
                        data     <= 8'h2B;
                        dc       <= 0;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 16;
                    end
                    16: begin
                        data     <= 8'h00;
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 17;
                    end
                    17: begin
                        data     <= 8'h00;
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 18;
                    end
                    18: begin
                        data     <= 8'h01;
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 19;
                    end
                    19: begin
                        data     <= 8'h3F;
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 20;
                    end
                    20: begin
                        data     <= 8'h2C;
                        dc       <= 0;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        pix_cnt  <= 0;
                        state    <= 21;
                    end
                    21: begin
                        if (pix_cnt < N_PIXELS) begin
                            data     <= 8'hF8;
                            dc       <= 1;
                            bit_cnt  <= 7;
                            spi_busy <= 1;
                            cs       <= 0;
                            state    <= 22;
                        end else
                            state <= 23;
                    end
                    22: begin
                        data     <= 8'h00;
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        pix_cnt  <= pix_cnt + 1;
                        state    <= 21;
                    end
                    23: ;
                    default: state <= 0;
                endcase
            end
        end
    end

endmodule
