module touch_controller(
    input clk,
    input rst,

    input miso,
    output reg mosi,
    output reg sclk,
    output reg cs,
    input irq,              // active LOW

    output reg [11:0] touch_x,
    output reg [11:0] touch_y,
    output reg touch_valid
);

    localparam [2:0] ST_IDLE      = 3'd0;
    localparam [2:0] ST_SEND_CMDX = 3'd1;
    localparam [2:0] ST_READ_X    = 3'd2;
    localparam [2:0] ST_SEND_CMDY = 3'd3;
    localparam [2:0] ST_READ_Y    = 3'd4;
    localparam [2:0] ST_DONE      = 3'd5;

    // Divide system clock to a safer touch-SPI clock.
    localparam [7:0] SPI_DIV = 8'd24;

    reg [2:0]  state;
    reg [7:0]  cmd;
    reg [15:0] data;
    reg [4:0]  bit_cnt;
    reg [7:0]  div_cnt;

    reg [11:0] x_s0, x_s1, x_s2;
    reg [11:0] y_s0, y_s1, y_s2;
    reg [1:0]  sample_cnt;

    reg [11:0] x_raw;
    reg [11:0] y_raw;

    wire spi_tick = (div_cnt == SPI_DIV);
    wire [15:0] shifted_data = {data[14:0], miso};

    wire [11:0] x_min_ab = (x_s0 < x_s1) ? x_s0 : x_s1;
    wire [11:0] x_max_ab = (x_s0 > x_s1) ? x_s0 : x_s1;
    wire [11:0] x_min    = (x_min_ab < x_s2) ? x_min_ab : x_s2;
    wire [11:0] x_max    = (x_max_ab > x_s2) ? x_max_ab : x_s2;
    wire [11:0] x_med    = x_s0 + x_s1 + x_s2 - x_min - x_max;

    wire [11:0] y_min_ab = (y_s0 < y_s1) ? y_s0 : y_s1;
    wire [11:0] y_max_ab = (y_s0 > y_s1) ? y_s0 : y_s1;
    wire [11:0] y_min    = (y_min_ab < y_s2) ? y_min_ab : y_s2;
    wire [11:0] y_max    = (y_max_ab > y_s2) ? y_max_ab : y_s2;
    wire [11:0] y_med    = y_s0 + y_s1 + y_s2 - y_min - y_max;

    always @(posedge clk) begin
        if (rst) begin
            state       <= ST_IDLE;
            cs          <= 1'b1;
            sclk        <= 1'b0;
            mosi        <= 1'b0;
            touch_valid <= 1'b0;
            bit_cnt     <= 5'd0;
            div_cnt     <= 8'd0;
            data        <= 16'd0;
            sample_cnt  <= 2'd0;
            x_s0        <= 12'd0;
            x_s1        <= 12'd0;
            x_s2        <= 12'd0;
            y_s0        <= 12'd0;
            y_s1        <= 12'd0;
            y_s2        <= 12'd0;
            x_raw       <= 12'd0;
            y_raw       <= 12'd0;
            touch_x     <= 12'd0;
            touch_y     <= 12'd0;
        end else begin
            touch_valid <= 1'b0; // pulse for one cycle when a filtered sample is ready

            if (div_cnt == SPI_DIV) div_cnt <= 8'd0;
            else div_cnt <= div_cnt + 8'd1;

            case (state)
                ST_IDLE: begin
                    cs   <= 1'b1;
                    sclk <= 1'b0;
                    if (!irq) begin
                        cs      <= 1'b0;
                        cmd     <= 8'hD0; // X conversion command
                        bit_cnt <= 5'd7;
                        state   <= ST_SEND_CMDX;
                    end
                end

                ST_SEND_CMDX: begin
                    if (spi_tick) begin
                        sclk <= ~sclk;
                        if (sclk == 1'b0) begin
                            mosi <= cmd[bit_cnt];
                        end else begin
                            if (bit_cnt == 0) begin
                                bit_cnt <= 5'd0;
                                data    <= 16'd0;
                                state   <= ST_READ_X;
                            end else begin
                                bit_cnt <= bit_cnt - 5'd1;
                            end
                        end
                    end
                end

                ST_READ_X: begin
                    if (spi_tick) begin
                        sclk <= ~sclk;
                        if (sclk == 1'b1) begin
                            data <= shifted_data;
                            if (bit_cnt == 15) begin
                                x_raw   <= shifted_data[14:3];
                                cmd     <= 8'h90; // Y conversion command
                                bit_cnt <= 5'd7;
                                state   <= ST_SEND_CMDY;
                            end else begin
                                bit_cnt <= bit_cnt + 5'd1;
                            end
                        end
                    end
                end

                ST_SEND_CMDY: begin
                    if (spi_tick) begin
                        sclk <= ~sclk;
                        if (sclk == 1'b0) begin
                            mosi <= cmd[bit_cnt];
                        end else begin
                            if (bit_cnt == 0) begin
                                bit_cnt <= 5'd0;
                                data    <= 16'd0;
                                state   <= ST_READ_Y;
                            end else begin
                                bit_cnt <= bit_cnt - 5'd1;
                            end
                        end
                    end
                end

                ST_READ_Y: begin
                    if (spi_tick) begin
                        sclk <= ~sclk;
                        if (sclk == 1'b1) begin
                            data <= shifted_data;
                            if (bit_cnt == 15) begin
                                y_raw <= shifted_data[14:3];
                                cs    <= 1'b1;
                                sclk  <= 1'b0;
                                state <= ST_DONE;
                            end else begin
                                bit_cnt <= bit_cnt + 5'd1;
                            end
                        end
                    end
                end

                ST_DONE: begin
                    // 3-sample median filter improves stability for resistive touch.
                    if (sample_cnt == 0) begin
                        x_s0 <= x_raw; y_s0 <= y_raw;
                    end else if (sample_cnt == 1) begin
                        x_s1 <= x_raw; y_s1 <= y_raw;
                    end else begin
                        x_s2 <= x_raw; y_s2 <= y_raw;
                    end

                    if (sample_cnt == 2) begin
                        touch_x     <= x_med;
                        touch_y     <= y_med;
                        touch_valid <= 1'b1;
                        sample_cnt  <= 2'd0;
                    end else begin
                        sample_cnt <= sample_cnt + 2'd1;
                    end

                    if (!irq) begin
                        cs      <= 1'b0;
                        cmd     <= 8'hD0;
                        bit_cnt <= 5'd7;
                        state   <= ST_SEND_CMDX;
                    end else begin
                        state <= ST_IDLE;
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end
endmodule