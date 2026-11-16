//-------------------
//uart_pkg.sv
//Segur orden de dependencias
//-----------------------

`timescale 1ns/1ps

package uart_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    //verificar nombres que le ponen Christian y Yuliana
    `include //cfg
    `include //agent wb
    `include //agent uart
    `include //ral
    `include //model/scoreboard
    `include //coverage
    `include //env
    `include //seq
    `include //test
endpackage : uart_pkg
