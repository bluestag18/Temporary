`timescale 1ns/1ps

module spi_tft_touch_top (
    input  clk,
    input  rst,

    // Touch controller SPI
    output t_cs,
    output tclk,
    input  tdo,
    output tdi,
    input  t_irq,

    // TFT display SPI/control
    output lcd_mosi,
    output lcd_sclk,
    output lcd_cs,
    output lcd_dc,
    output lcd_rst,

    // Debug LEDs
    output led_irq,
    output led_touch
);

    wire [11:0] touch_x;
    wire [11:0] touch_y;
    wire        touch_valid;
    reg  [23:0] touch_led_cnt;

    // Raw interrupt visibility: LED on when panel reports touch.
    assign led_irq = ~t_irq;
    assign led_touch = (touch_led_cnt != 24'd0);

    touch_controller u_touch (
        .clk(clk),
        .rst(rst),
        .miso(tdo),
        .mosi(tdi),
        .sclk(tclk),
        .cs(t_cs),
        .irq(t_irq),
        .touch_x(touch_x),
        .touch_y(touch_y),
        .touch_valid(touch_valid)
    );

    tft_img u_tft (
        .clk(clk),
        .rst(rst),
        .touch_valid(touch_valid),
        .touch_x(touch_x),
        .touch_y(touch_y),
        .mosi(lcd_mosi),
        .sclk(lcd_sclk),
        .cs(lcd_cs),
        .dc(lcd_dc),
        .rst_lcd(lcd_rst)
    );

    // Stretch one-cycle touch_valid pulse for visible LED feedback.
    always @(posedge clk) begin
        if (rst) begin
            touch_led_cnt <= 24'd0;
        end else if (touch_valid) begin
            // ~167 ms at 100 MHz (adjust as needed for your board clock).
            touch_led_cnt <= 24'd16_700_000;
        end else if (touch_led_cnt != 24'd0) begin
            touch_led_cnt <= touch_led_cnt - 24'd1;
        end
    end

endmodule
