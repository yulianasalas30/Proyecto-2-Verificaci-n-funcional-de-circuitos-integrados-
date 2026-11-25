`timescale 1ns/1ps

interface uart_ser_if (input logic clk);

  logic stx;
  logic srx;
  logic baud;

  // contador de bordes de reloj que los monitores lo usan para estampar cada
  // transacción con el borde en que ocurrio.
  longint unsigned cnt = 0;
  always @(posedge clk) cnt <= cnt + 1;

  clocking drv_cb @(posedge clk);
    default input #1step output #1;
    output srx;
    input  stx, cnt;
  endclocking

  clocking mon_cb @(posedge clk);
    default input #1step;
    input stx, srx, baud, cnt;
  endclocking

  modport drv (clocking drv_cb);
  modport mon (clocking mon_cb);

endinterface : uart_ser_if
