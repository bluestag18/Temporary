`timescale 1ns/1ps
//
// Touch + TFT integration smoke test (FAST_SIM):
//   iverilog -g2012 -DFAST_SIM -o sim_touch_top \
//     tb_spi_tft_touch_top.v spi_tft_touch_top.v touch_inp.v spi_tft_img.v && vvp sim_touch_top
//

module tb_spi_tft_touch_top;

    localparam integer IMG_W = 64;
    localparam integer IMG_H = 64;
    localparam integer N_PIX = IMG_W * IMG_H;

    // Desired mapped touch point in FAST_SIM image space.
    localparam integer X_PIX = 32;
    localparam integer Y_PIX = 16;

    // Raw ADC values that map to X_PIX/Y_PIX: mapped = (raw * 64) >> 12 => raw / 64
    localparam [11:0] X_RAW = X_PIX * 12'd64;
    localparam [11:0] Y_RAW = Y_PIX * 12'd64;

    reg clk = 1'b0;
    reg rst = 1'b1;

    wire t_cs, tclk, tdi;
    reg  tdo = 1'b0;
    reg  t_irq = 1'b1; // active low

    wire lcd_mosi, lcd_sclk, lcd_cs, lcd_dc, lcd_rst;
    wire led_irq, led_touch;

    spi_tft_touch_top dut (
        .clk(clk),
        .rst(rst),
        .t_cs(t_cs),
        .tclk(tclk),
        .tdo(tdo),
        .tdi(tdi),
        .t_irq(t_irq),
        .lcd_mosi(lcd_mosi),
        .lcd_sclk(lcd_sclk),
        .lcd_cs(lcd_cs),
        .lcd_dc(lcd_dc),
        .lcd_rst(lcd_rst),
        .led_irq(led_irq),
        .led_touch(led_touch)
    );

    always #5 clk = ~clk;

    // --------------------------
    // Fake touch controller IC
    // --------------------------
    reg [5:0] touch_bit_idx = 6'd0;
    reg [15:0] tx_word = 16'd0;
    reg touch_phase_xy = 1'b0; // 0->send X word, 1->send Y word

    always @(posedge t_cs or posedge rst) begin
        if (rst) begin
            touch_bit_idx <= 6'd0;
            tx_word <= 16'd0;
            touch_phase_xy <= 1'b0;
            tdo <= 1'b0;
        end else begin
            touch_bit_idx <= 6'd0;
            tx_word <= 16'd0;
        end
    end

    // Master samples MISO on touch falling edge in this controller,
    // so update TDO on touch rising edge for setup time.
    always @(posedge tclk) begin
        if (!t_cs) begin
            touch_bit_idx <= touch_bit_idx + 6'd1;

            if (touch_bit_idx == 6'd7) begin
                // after 8 command bits, prepare first read word
                tx_word <= touch_phase_xy ? {Y_RAW, 3'b000, 1'b0} : {X_RAW, 3'b000, 1'b0};
                tdo <= touch_phase_xy ? Y_RAW[11] : X_RAW[11];
            end else if ((touch_bit_idx >= 6'd8) && (touch_bit_idx <= 6'd22)) begin
                tx_word <= {tx_word[14:0], 1'b0};
                tdo <= tx_word[14];
                if (touch_bit_idx == 6'd22) begin
                    touch_phase_xy <= ~touch_phase_xy;
                end
            end else if (touch_bit_idx == 6'd23) begin
                // after second command starts, prepare second read word
                tx_word <= touch_phase_xy ? {Y_RAW, 3'b000, 1'b0} : {X_RAW, 3'b000, 1'b0};
                tdo <= touch_phase_xy ? Y_RAW[11] : X_RAW[11];
            end else if ((touch_bit_idx >= 6'd24) && (touch_bit_idx <= 6'd38)) begin
                tx_word <= {tx_word[14:0], 1'b0};
                tdo <= tx_word[14];
                if (touch_bit_idx == 6'd38) begin
                    touch_phase_xy <= ~touch_phase_xy;
                end
            end
        end
    end

    // Keep panel "pressed" long enough to get filtered touch samples.
    initial begin
        #100;
        rst = 1'b0;
        t_irq = 1'b0;
        wait (dut.u_touch.touch_valid == 1'b1);
        repeat (200) @(posedge clk);
        t_irq = 1'b1;
    end

    // -----------------------------------------------
    // Monitor pixel stream at TFT engine source point
    // -----------------------------------------------
    reg [16:0] last_checked_pix_cnt = 17'h1FFFF;
    integer cross_x = X_PIX;
    integer cross_y = Y_PIX;
    reg center_locked = 1'b0;
    integer seen_cross_ok = 0;
    integer expected_pixels = N_PIX;

    function is_crosshair;
        input integer x;
        input integer y;
        integer dx, dy;
        begin
            dx = (x >= cross_x) ? (x - cross_x) : (cross_x - x);
            dy = (y >= cross_y) ? (y - cross_y) : (cross_y - y);
            is_crosshair = ((dx <= 1) && (dy <= 14)) || ((dy <= 1) && (dx <= 14));
        end
    endfunction

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            last_checked_pix_cnt <= 17'h1FFFF;
            seen_cross_ok <= 0;
        end else begin
            if (!center_locked && dut.u_tft.touch_valid) begin
                cross_x = dut.u_tft.touch_px;
                cross_y = dut.u_tft.touch_py;
                center_locked <= 1'b1;
            end

            // Check once per pixel in the active pixel streaming state.
            if ((dut.u_tft.state == 8'd21) && (dut.u_tft.pix_cnt != last_checked_pix_cnt)) begin
                if (is_crosshair(dut.u_tft.pix_x, dut.u_tft.pix_y)) begin
                    if (dut.u_tft.pix_word_fx !== 16'hFFFF) begin
                        $display("FAIL: crosshair pixel (%0d,%0d) not white, got %h",
                                 dut.u_tft.pix_x, dut.u_tft.pix_y, dut.u_tft.pix_word_fx);
                        $finish(1);
                    end
                    seen_cross_ok <= seen_cross_ok + 1;
                end
                last_checked_pix_cnt <= dut.u_tft.pix_cnt;
            end

            if (dut.u_tft.state == 8'd23) begin
                if (!center_locked) begin
                    $display("FAIL: no touch sample captured before frame end");
                    $finish(1);
                end
                if (seen_cross_ok < 8) begin
                    $display("FAIL: too few verified crosshair pixels (seen=%0d)", seen_cross_ok);
                    $finish(1);
                end
                $display("PASS: crosshair verified at touch (%0d,%0d), white hits=%0d across %0d pixels",
                         cross_x, cross_y, seen_cross_ok, expected_pixels);
                $finish(0);
            end
        end
    end

    initial begin
        // Safety timeout.
        repeat (2_500_000) @(posedge clk);
        $display("FAIL: timeout waiting for TFT crosshair verification");
        $finish(1);
    end

endmodule
