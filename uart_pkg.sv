//-------------------
//uart_pkg.sv
//Segur orden de dependencias
//--------------------------------
`timescale 1ns/1ps

package uart_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  // PEND P-05 (Cris): nombres y extensión de sus tres archivos.
  `include "uart_cfg.sv"           // configuraciones y plusargs (Cris)
  `include "wb_agent.sv"           // agente Wishbone, wb_item (Yuliana)
  `include "ser_agent.sv"          // agente serie, ser_item (Cris)
  `include "modem_agent.sv"        // agente de módem, modem_item (Cris)
  `include "uart_ral.sv"           // RAL, adaptador y predictor (Yuliana)
  `include "uart_scoreboard.svh"   // modelo de referencia y scoreboard
  `include "uart_cov.svh"          // covergroups, clase uart_coverage
  `include "uart_env.sv"           // ambiente y secuenciador virtual (Yuliana)

  // uart_seqs.sv declara p_sequencer como uart_vsqr y el env define la clase
  // uart_vsequencer: es la misma.
  typedef uart_vsequencer uart_vsqr;

  `include "uart_seqs.sv"          // secuencias (Yuliana)
  `include "uart_test.svh"         // prueba
endpackage : uart_pkg