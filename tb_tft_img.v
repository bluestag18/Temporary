`timescale 1ns/1ps
// Smoke: compile + run from Books/Verilog so $readmemh finds img_rgb565.mem
//   iverilog -g2012 -DFAST_SIM -o sim_img tb_tft_img.v spi_tft_img.v && vvp sim_img

module tb_tft_img;

    reg clk = 0;
    reg rst = 1;
    wire mosi, sclk, cs, dc, rst_lcd;

    tft_img uut (
        .clk(clk),
        .rst(rst),
        .touch_valid(1'b0),
        .touch_x(12'd0),
        .touch_y(12'd0),
        .mosi(mosi),
        .sclk(sclk),
        .cs(cs),
        .dc(dc),
        .rst_lcd(rst_lcd)
    );

    always #5 clk = ~clk;

    initial begin
        #100 rst = 0;
        repeat (500_000) @(posedge clk);
        $display("tb_tft_img: timeout (no fatal) — check waves if needed");
        $finish(0);
    end

endmodule
