
// tb_top.sv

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

 
  wb_if       wb_if0  (clk);
  uart_ser_if ser_if0 (clk);
  modem_if    mdm_if0 (clk);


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


    bind uart_top uart_sva u_uart_sva (
    .wb_clk_i (wb_clk_i), .wb_rst_i (wb_rst_i), .wb_adr_i (wb_adr_i), .wb_dat_i (wb_dat_i),
    .wb_dat_o (wb_dat_o), .wb_sel_i (wb_sel_i), .wb_we_i  (wb_we_i),  .wb_stb_i (wb_stb_i),
    .wb_cyc_i (wb_cyc_i), .wb_ack_o (wb_ack_o), .int_o    (int_o),
    .stx_pad_o (stx_pad_o), .rts_pad_o (rts_pad_o), .dtr_pad_o (dtr_pad_o)
  );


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