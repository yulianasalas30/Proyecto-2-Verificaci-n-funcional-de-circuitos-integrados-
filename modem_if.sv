`timescale 1ns/1ps

interface modem_if (input logic clk);

  logic rts;
  logic dtr;
  logic cts;
  logic dsr;
  logic ri;
  logic dcd;

  longint unsigned cnt = 0;
  always @(posedge clk) cnt <= cnt + 1;

  clocking drv_cb @(posedge clk);
    default input #1step output #1;
    output cts, dsr, ri, dcd;
    input  rts, dtr, cnt;
  endclocking

  clocking mon_cb @(posedge clk);
    default input #1step;
    input rts, dtr, cts, dsr, ri, dcd, cnt;
  endclocking

  modport drv (clocking drv_cb);
  modport mon (clocking mon_cb);

endinterface : modem_if
