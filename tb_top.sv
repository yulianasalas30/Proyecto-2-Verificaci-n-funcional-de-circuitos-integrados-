// --------------------------------------
// tb_top.sv
// Banco de pruebas del UART 16550 (bus de 32 bits, sin baud_o).
// Reloj, DUT, interfaces, bind de las aserciones y publicación de las
// interfaces en uvm_config_db. El reset lo genera el driver Wishbone.
// --------------------------------------
`timescale 1ns/1ps

`include "wb_if.sv"      // PEND P-05 (Cris): nombre de los archivos de las interfaces
`include "uart_if.sv"
`include "uart_sva.sv"   // aserciones (Cris)
`include "uart_pkg.sv"

module tb_top;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import uart_pkg::*;

  // Reloj de 50 MHz: periodo de 20 ns, medio periodo de 10 ns
  logic clk = 1'b0;
  always #10 clk = ~clk;

  // wb_if (la usan el driver y el monitor Wishbone): rst, adr[4:0],
  // dat_m2s[31:0], dat_s2m[31:0], we, stb, cyc, sel[3:0], ack e irq (int_o),
  // con los clocking blocks drv_cb y mon_cb (este último con cnt).
  // PEND P-05 (Cris): uart_if trae stx, srx, rts, cts, dtr, dsr, ri, dcd, y
  // lo usan el agente serie y el de módem.
  wb_if   wb_if0   (clk);
  uart_if uart_if0 (clk);

  uart_top dut (
    .wb_clk_i (clk),
    // Wishbone
    .wb_rst_i (wb_if0.rst),
    .wb_adr_i (wb_if0.adr),
    .wb_dat_i (wb_if0.dat_m2s),
    .wb_dat_o (wb_if0.dat_s2m),
    .wb_we_i  (wb_if0.we),
    .wb_stb_i (wb_if0.stb),
    .wb_cyc_i (wb_if0.cyc),
    .wb_sel_i (wb_if0.sel),
    .wb_ack_o (wb_if0.ack),
    .int_o    (wb_if0.irq),
    // Serie
    .stx_pad_o (uart_if0.stx),
    .srx_pad_i (uart_if0.srx),
    // Módem
    .rts_pad_o (uart_if0.rts),
    .cts_pad_i (uart_if0.cts),
    .dtr_pad_o (uart_if0.dtr),
    .dsr_pad_i (uart_if0.dsr),
    .ri_pad_i  (uart_if0.ri),
    .dcd_pad_i (uart_if0.dcd)
  );

  // Aserciones enlazadas a la instancia del DUT. Con .* los puertos de
  // uart_sva se conectan a las señales de uart_top que se llamen igual.
  // PEND P-27 (Cris): puertos de uart_sva y si necesita señales internas
  // (por ejemplo tstate o rstate de las instancias de uart_regs).
  bind uart_top uart_sva u_uart_sva (.*);

  // PEND P-25 (Cris): valor inicial de cts, dsr, ri y dcd. Lo debe poner la
  // interfaz o el agente de módem, no este módulo.

  initial begin
    uvm_config_db#(virtual wb_if)::set  (null, "uvm_test_top", "wb_if",   wb_if0);
    uvm_config_db#(virtual uart_if)::set(null, "uvm_test_top", "uart_if", uart_if0);
    run_test("uart_test");
  end

`ifdef DUMP_VCD
  initial begin
    $dumpfile("tb_top.vcd");
    $dumpvars(0, tb_top);
  end
`endif

endmodule : tb_top