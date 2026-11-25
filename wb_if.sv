`timescale 1ns/1ps
`include "uart_defines.v"

interface wb_if (input logic clk);

  logic                         rst;      // reset asíncrono activo en alto
  logic [`UART_ADDR_WIDTH-1:0]  adr;
  logic [`UART_DATA_WIDTH-1:0]  dat_m2s;
  logic [`UART_DATA_WIDTH-1:0]  dat_s2m;
  logic [3:0]                   sel;
  logic                         we;
  logic                         stb;
  logic                         cyc;
  logic                         ack;
  logic                         irq;      // int_o del DUT

  // Contador de bordes de reloj los monitores lo usan para estampar cada
  // transacción con el borde en que ocurrio
  longint unsigned cnt = 0;
  always @(posedge clk) cnt <= cnt + 1;

  // cclocking block del driver este maneja las señales del maestro un poco
  // después del flanco y muestrea las respuestas justo antes del flanco
  clocking drv_cb @(posedge clk);
    default input #1step output #1;
    output rst, adr, dat_m2s, sel, we, stb, cyc;
    input  dat_s2m, ack, irq, cnt;
  endclocking

  // clocking block del monitor
  clocking mon_cb @(posedge clk);
    default input #1step;
    input rst, adr, dat_m2s, dat_s2m, sel, we, stb, cyc, ack, irq, cnt;
  endclocking

  modport drv (clocking drv_cb, input rst);
  modport mon (clocking mon_cb);

endinterface : wb_if
