`timescale 1ns/1ps
//
// Compile with FAST_SIM so tft_red uses short delays, fast SPI tick, and 32 pixels:
//   iverilog -g2012 -DFAST_SIM -o sim_tb tb_tft.v spi_tft_red.v && vvp sim_tb
//
// Full-length check (long run, ~tens of seconds depending on simulator):
//   iverilog -g2012 -o sim_tb tb_tft.v spi_tft_red.v && vvp sim_tb
//

module tb_tft;

`ifdef FAST_SIM
    localparam integer EXP_PIX        = 32;
    // 10 ms @ 100 MHz (10 ns period)
    localparam integer TIMEOUT_CYCLES = 1_000_000;
`else
    localparam integer EXP_PIX        = 76800;
    // Verilog `integer` is 32-bit signed (max ~2.147e9) — stay below that.
    // ~21 s @ 100 MHz; enough for ~200 ms delays + slow SPI + 153600 pixel bytes.
    localparam integer TIMEOUT_CYCLES = 2_100_000_000;
`endif

    localparam integer INIT_BYTES      = 17;
    localparam integer EXPECTED_BYTES  = INIT_BYTES + 2 * EXP_PIX;

    reg clk = 0;
    reg rst = 1;

    wire mosi, sclk, cs, dc, rst_lcd;

    tft_red uut (
        .clk(clk),
        .rst(rst),
        .mosi(mosi),
        .sclk(sclk),
        .cs(cs),
        .dc(dc),
        .rst_lcd(rst_lcd)
    );

    always #5 clk = ~clk;

    // ILI9341 transaction stream: {DC, byte}; DC=0 command, DC=1 data/param
    reg [8:0] golden_init [0:INIT_BYTES-1];

    initial begin
        golden_init[0]  = {1'b0, 8'h11};
        golden_init[1]  = {1'b0, 8'h29};
        golden_init[2]  = {1'b0, 8'h3A};
        golden_init[3]  = {1'b1, 8'h55};
        golden_init[4]  = {1'b0, 8'h36};
        golden_init[5]  = {1'b1, 8'h48};
        golden_init[6]  = {1'b0, 8'h2A};
        golden_init[7]  = {1'b1, 8'h00};
        golden_init[8]  = {1'b1, 8'h00};
        golden_init[9]  = {1'b1, 8'h00};
        golden_init[10] = {1'b1, 8'hEF};
        golden_init[11] = {1'b0, 8'h2B};
        golden_init[12] = {1'b1, 8'h00};
        golden_init[13] = {1'b1, 8'h00};
        golden_init[14] = {1'b1, 8'h01};
        golden_init[15] = {1'b1, 8'h3F};
        golden_init[16] = {1'b0, 8'h2C};
    end

    reg [7:0] shift_reg = 8'd0;
    reg [2:0] bit_cnt = 3'd0;
    reg [7:0] last_byte;
    integer   spi_rx_idx = 0;
    reg       all_done = 1'b0;

    task check_spi_byte;
        input integer idx;
        input [7:0] bytev;
        input dcv;
        integer k;
        reg [8:0] got;
        reg [8:0] exp;
        begin
            got = {dcv, bytev};
            if (idx < INIT_BYTES) begin
                exp = golden_init[idx];
                if (got !== exp) begin
                    $display("FAIL @%0t: SPI idx=%0d expected %h got %h",
                             $time, idx, exp, got);
                    $finish(1);
                end
            end else if (idx < EXPECTED_BYTES) begin
                k = idx - INIT_BYTES;
                if (dcv !== 1'b1) begin
                    $display("FAIL @%0t: pixel phase DC must be 1 (idx=%0d)",
                             $time, idx);
                    $finish(1);
                end
                if (k[0] == 1'b0) begin
                    if (bytev !== 8'hF8) begin
                        $display("FAIL @%0t: pixel high byte idx=%0d got %h",
                                 $time, idx, bytev);
                        $finish(1);
                    end
                end else begin
                    if (bytev !== 8'h00) begin
                        $display("FAIL @%0t: pixel low byte idx=%0d got %h",
                                 $time, idx, bytev);
                        $finish(1);
                    end
                end
            end else begin
                $display("FAIL @%0t: extra SPI byte (idx=%0d)", $time, idx);
                $finish(1);
            end
        end
    endtask

    always @(posedge sclk or posedge rst) begin
        if (rst) begin
            shift_reg  <= 8'd0;
            bit_cnt    <= 3'd0;
            spi_rx_idx = 0;
            all_done   <= 1'b0;
        end else begin
            if (cs !== 1'b0) begin
                $display("FAIL @%0t: CS must be low while SCLK toggles", $time);
                $finish(1);
            end

            if (bit_cnt == 3'd7) begin
                last_byte = {shift_reg[6:0], mosi};
                check_spi_byte(spi_rx_idx, last_byte, dc);
                spi_rx_idx = spi_rx_idx + 1;
                if (spi_rx_idx == EXPECTED_BYTES)
                    all_done <= 1'b1;
                shift_reg <= {shift_reg[6:0], mosi};
                bit_cnt   <= 3'd0;
            end else begin
                shift_reg <= {shift_reg[6:0], mosi};
                bit_cnt   <= bit_cnt + 3'd1;
            end
        end
    end

    initial begin
`ifdef FAST_SIM
        $display("tb_tft: FAST_SIM on, EXPECTED_BYTES=%0d EXP_PIX=%0d",
                 EXPECTED_BYTES, EXP_PIX);
`else
        $display("tb_tft: full timing, EXPECTED_BYTES=%0d EXP_PIX=%0d",
                 EXPECTED_BYTES, EXP_PIX);
`endif

        #100;
        rst = 0;

        begin : timeout_wait
            integer cyc;
            for (cyc = 0; cyc < TIMEOUT_CYCLES; cyc = cyc + 1) begin
                @(posedge clk);
                if (all_done === 1'b1) begin
                    $display("PASS: all %0d SPI bytes matched (DC + data)",
                             EXPECTED_BYTES);
                    $finish(0);
                end
            end
            $display("FAIL: timeout after %0d clk cycles (~%0d ms sim @100MHz) (got %0d / %0d SPI bytes)",
                     TIMEOUT_CYCLES,
                     (TIMEOUT_CYCLES / 100_000),
                     spi_rx_idx, EXPECTED_BYTES);
            $finish(1);
        end
    end

endmodule
