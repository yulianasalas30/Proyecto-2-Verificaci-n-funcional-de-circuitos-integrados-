// Testbench para verificar el UART
// Autor: David Leiton

`timescale 1ns/1ps

`include "uart_if.sv"//interfaz de uart
`include "uart_sva.sv"//aserciones
`include "uart_pkg.sv"//modulo uart pkg

module tb_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import uart_pkg::*;

    //Reloj 50 MHz

    logic clk = 1'b0;
    always #10 clk = ~clk;

    wb_if   wb_if0    (clk);
    uart_if uart_if0  (clk);


    uart_top dut(
        .wb_clk_i   (clk),
        //señales wishbone 
        .wb_rst_i   (wb_if0),
        .wb_adr_i   (uart_if0),
        .wb_dat_i   (uart_if0),
        .wb_dat_o   (uart_if0),
        .wb_we_i    (uart_if0),
        .wb_stb_i   (uart_if0),
        .wb_cyc_i   (uart_if0),
        .wb_ack_o   (uart_if0),
        .wb_sel_i   (uart_if0),

        //señales i/o
        .stx_pad_o   (uart_if0),
        .srx_pad_i   (uart_if0),

        //modem

        .rts_pad_o   (uart_if0),
        .cts_pad_i   (uart_if0),
        .dtr_pad_o   (uart_if0),
        .dsr_pad_i   (uart_if0),
        .ri_pad_i    (uart_if0),
        .dcd_pad_i   (uart_if0)

    );

    //parte de aserciones

    bind uart_top uart_sva u_uart_sva();//rellenar despues con las aserciones

    initial begin
        uvm_config_db#(virtual wb_if)::set(null, "uvm_test_top", "wb_if", wb_if0);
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