`timescale 1ns/1ps
//
// ILI9341 SPI: RGB565 from on-chip block ROM (* rom_style = "block" *).
// Synthesis: 320x240 landscape (MADCTL MX|MV|BGR), img_santhosh_rgb565.mem
//   (~1.23 Mbit BRAM — fits XC7A35T ~50x36Kb with margin).
// FAST_SIM: 64x64 centered portrait, img_rgb565.mem (quick iverilog smoke).
//

module tft_img (
    input clk,
    input rst,
    input touch_valid,
    input [11:0] touch_x,
    input [11:0] touch_y,

    output reg mosi,
    output reg sclk,
    output reg cs,
    output reg dc,
    output reg rst_lcd
);

`ifdef FAST_SIM
    localparam integer IMG_W = 64;
    localparam integer IMG_H = 64;
    localparam [7:0] MADCTL_VAL = 8'h48;
    localparam [15:0] SC_COL = 16'h0058;
    localparam [15:0] EC_COL = 16'h0097;
    localparam [15:0] SC_ROW = 16'h0080;
    localparam [15:0] EC_ROW = 16'h00BF;
`else
    localparam integer IMG_W = 320;
    localparam integer IMG_H = 240;
    // Landscape: CASET 0..319, RASET 0..239 (same 76_800 px as full portrait).
    localparam [7:0] MADCTL_VAL = 8'h68;  // MX|MV|BGR; try 8'hE8 if mirrored
    localparam [15:0] SC_COL = 16'h0000;
    localparam [15:0] EC_COL = 16'h013F;
    localparam [15:0] SC_ROW = 16'h0000;
    localparam [15:0] EC_ROW = 16'h00EF;
`endif

    localparam integer N_PIXELS = IMG_W * IMG_H;

`ifdef FAST_SIM
    localparam integer T_RST_HALF      = 500;
    localparam integer T_SLPOUT_WAIT   = 1000;
    localparam integer T_DISPON_WAIT   = 100;
    wire tick = 1'b1;
`else
    localparam integer T_RST_HALF      = 5_000_000;
    localparam integer T_SLPOUT_WAIT   = 10_000_000;
    localparam integer T_DISPON_WAIT   = 1_000_000;
    reg [7:0] div;
    wire tick = (div == 0);
    always @(posedge clk) div <= div + 1;
`endif

    (* rom_style = "block" *)
    reg [15:0] img_rom [0:N_PIXELS-1];

    initial begin
`ifdef FAST_SIM
        $readmemh("img_rgb565.mem", img_rom);
`else
        $readmemh("img_santhosh_rgb565.mem", img_rom);
`endif
    end

    reg [7:0]  data;
    reg [3:0]  bit_cnt;
    reg        spi_busy;
    reg [7:0]  state;
    reg [31:0] delay;
    reg [16:0] pix_cnt;
    reg [9:0]  pix_x;
    reg [8:0]  pix_y;

    reg [9:0]  touch_px;
    reg [8:0]  touch_py;

    wire [15:0] pix_word = (pix_cnt < N_PIXELS) ? img_rom[pix_cnt] : 16'd0;
    wire [10:0] dx = (pix_x >= touch_px) ? (pix_x - touch_px) : (touch_px - pix_x);
    wire [9:0]  dy = (pix_y >= touch_py) ? (pix_y - touch_py) : (touch_py - pix_y);
    wire touch_cross = (dx <= 10'd1 && dy <= 10'd14) || (dy <= 10'd1 && dx <= 11'd14);
    wire [15:0] pix_word_fx = touch_cross ? 16'hFFFF : pix_word;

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
            pix_x    <= 0;
            pix_y    <= 0;
            touch_px <= 0;
            touch_py <= 0;
        end else begin
            if (touch_valid) begin
                // Map 12-bit touch ADC space (0..4095) to active panel pixels.
                touch_px <= (touch_x * IMG_W) >> 12;
                touch_py <= (touch_y * IMG_H) >> 12;
            end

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
                        data     <= MADCTL_VAL;
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 10;
                    end
                    // CASET: SC_COL .. EC_COL
                    10: begin
                        data     <= 8'h2A;
                        dc       <= 0;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 11;
                    end
                    11: begin
                        data     <= SC_COL[15:8];
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 12;
                    end
                    12: begin
                        data     <= SC_COL[7:0];
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 13;
                    end
                    13: begin
                        data     <= EC_COL[15:8];
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 14;
                    end
                    14: begin
                        data     <= EC_COL[7:0];
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 15;
                    end
                    // RASET: SC_ROW .. EC_ROW
                    15: begin
                        data     <= 8'h2B;
                        dc       <= 0;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 16;
                    end
                    16: begin
                        data     <= SC_ROW[15:8];
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 17;
                    end
                    17: begin
                        data     <= SC_ROW[7:0];
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 18;
                    end
                    18: begin
                        data     <= EC_ROW[15:8];
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        state    <= 19;
                    end
                    19: begin
                        data     <= EC_ROW[7:0];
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
                        pix_x    <= 0;
                        pix_y    <= 0;
                        state    <= 21;
                    end
                    21: begin
                        if (pix_cnt < N_PIXELS) begin
                            data     <= pix_word_fx[15:8];
                            dc       <= 1;
                            bit_cnt  <= 7;
                            spi_busy <= 1;
                            cs       <= 0;
                            state    <= 22;
                        end else
                            state <= 23;
                    end
                    22: begin
                        data     <= pix_word_fx[7:0];
                        dc       <= 1;
                        bit_cnt  <= 7;
                        spi_busy <= 1;
                        cs       <= 0;
                        pix_cnt  <= pix_cnt + 1;
                        if (pix_x == (IMG_W - 1)) begin
                            pix_x <= 0;
                            pix_y <= pix_y + 1;
                        end else begin
                            pix_x <= pix_x + 1;
                        end
                        state    <= 21;
                    end
                    23: ;
                    default: state <= 0;
                endcase
            end
        end
    end

endmodule
