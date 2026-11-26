// --------------------------------------
// tb_top.sv
// Banco de pruebas del UART 16550 (bus de 32 bits, sin baud_o).
// Reloj, DUT, interfaces, bind de las aserciones y publicación de las
// interfaces en uvm_config_db. El reset lo genera el driver Wishbone.
// --------------------------------------
`timescale 1ns/1ps

// salen UART_ADDR_WIDTH y UART_DATA_WIDTH que usan también los agentes.
`include "wb_if.sv"
`include "uart_ser_if.sv"
`include "modem_if.sv"
`include "uart_sva.sv"
`include "uart_pkg.sv"

module tb_top;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import uart_pkg::*;

  // Reloj de 50 MHz: periodo de 20 ns, medio periodo de 10 ns
  logic clk = 1'b0;
  always #10 clk = ~clk;

  // wb_if: Wishbone e int_o (irq). uart_ser_if: stx y srx. modem_if: rts, dtr,
  // cts, dsr, ri y dcd. Las tres traen su contador de ciclos cnt, que los
  // monitores usan como estampa; arrancan juntas en 0, así que son comparables.
  wb_if       wb_if0  (clk);
  uart_ser_if ser_if0 (clk);
  modem_if    mdm_if0 (clk);

  // El reset se sostiene desde el tiempo 0: antes del primer flanco el driver
  // todavía no lo maneja y las aserciones de salidas sin X estarían activas.
  initial wb_if0.rst = 1'b1;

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
    .stx_pad_o (ser_if0.stx),
    .srx_pad_i (ser_if0.srx),
    // Módem
    .rts_pad_o (mdm_if0.rts),
    .cts_pad_i (mdm_if0.cts),
    .dtr_pad_o (mdm_if0.dtr),
    .dsr_pad_i (mdm_if0.dsr),
    .ri_pad_i  (mdm_if0.ri),
    .dcd_pad_i (mdm_if0.dcd)
  );

  // Aserciones enlazadas a la instancia del DUT. Con .* los puertos de
  // uart_sva se conectan a las señales de uart_top que se llamen igual.
  // Los puertos de uart_sva (wb_*, int_o, stx_pad_o, rts_pad_o, dtr_pad_o)
  // existen todos en uart_top, con los mismos nombres.
  bind uart_top uart_sva u_uart_sva (.*);

  // cts, dsr, ri y dcd quedan en 1 (inactivos) cuando arranca modem_driver.

  initial begin
    uvm_config_db#(virtual wb_if)::set       (null, "uvm_test_top", "wb_if",  wb_if0);
    uvm_config_db#(virtual uart_ser_if)::set (null, "uvm_test_top", "ser_if", ser_if0);
    uvm_config_db#(virtual modem_if)::set    (null, "uvm_test_top", "mdm_if", mdm_if0);
    run_test("uart_test");
  end

`ifdef DUMP_VCD
  initial begin
    $dumpfile("tb_top.vcd");
    $dumpvars(0, tb_top);
  end
`endif

endmodule : tb_top