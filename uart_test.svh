// -----------------------------------------------------------------------------
// uart_test.svh
// Prueba base: la única prueba del proyecto. Los casos de esquina se obtienen
// con plusargs (archivos *.args), no con pruebas nuevas.
// -----------------------------------------------------------------------------

class uart_test extends uvm_test;
  `uvm_component_utils(uart_test)

  uart_env     env;
  uart_env_cfg cfg;
  int unsigned timeout_us = 2000000;   // 2 s de simulación (100 M de ciclos a 50 MHz)

  function new(string name = "uart_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction : new

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    // uart_env_cfg (Cris) contiene los sub-objetos wb, ser, mdm y scb, y es
    // el env quien los reparte a los agentes y al scoreboard.
    cfg = uart_env_cfg::type_id::create("cfg");

    // Cada agente recibe su interfaz: wb_if (Wishbone e int_o), uart_ser_if
    // (stx y srx) y modem_if (rts, dtr, cts, dsr, ri, dcd). El monitor de
    // módem también observa int_o, por eso lleva la misma wb_if.
    if (!uvm_config_db#(virtual wb_if)::get(this, "", "wb_if", cfg.wb.vif))
      `uvm_fatal("NOVIF", "wb_if no está en uvm_config_db")
    if (!uvm_config_db#(virtual uart_ser_if)::get(this, "", "ser_if", cfg.ser.vif))
      `uvm_fatal("NOVIF", "ser_if no está en uvm_config_db")
    if (!uvm_config_db#(virtual modem_if)::get(this, "", "mdm_if", cfg.mdm.vif))
      `uvm_fatal("NOVIF", "mdm_if no está en uvm_config_db")
    cfg.mdm.irq_vif = cfg.wb.vif;

    cfg.parse_plusargs();
    // "env*" cubre a env y a todo lo que cuelga de él (scb, agentes, cobertura)
    uvm_config_db#(uart_env_cfg)::set(this, "env*", "cfg", cfg);
    env = uart_env::type_id::create("env", this);

    // Tiempo máximo de simulación. uart_env_cfg no trae este knob, así que se
    // lee aquí: +UART_TIMEOUT_US=<microsegundos>.
    // PEND P-28 (Cris): agregarlo a uart_stim_cfg y a la tabla 7 del plan.
    void'($value$plusargs("UART_TIMEOUT_US=%d", timeout_us));
    uvm_top.set_timeout(timeout_us * 1us, 0);
  endfunction : build_phase

  function void end_of_elaboration_phase(uvm_phase phase);
    cfg.print_knobs();
  endfunction : end_of_elaboration_phase

  task run_phase(uvm_phase phase);
    uart_main_vseq vseq;

    phase.raise_objection(this, "uart_main_vseq");

    // Después de bajar la objeción se espera un poco más para que el scoreboard
    // procese lo que todavía va con retraso (lag).
    phase.get_objection().set_drain_time(this, (env.scb.lag + 64) * 20ns);

    vseq = uart_main_vseq::type_id::create("vseq");
    vseq.start(env.vsqr);

    phase.drop_objection(this, "uart_main_vseq");
  endtask : run_phase

  function void report_phase(uvm_phase phase);
    uvm_report_server svr = uvm_report_server::get_server();
    int num = svr.get_severity_count(UVM_ERROR) + svr.get_severity_count(UVM_FATAL);
    if (num == 0)
      `uvm_info("RESULT", "*** PASO LA PRUEBA ***", UVM_NONE)
    else
      `uvm_info("RESULT", $sformatf("*** FALLÓ LA PRUEBA: %0d errores ***", num), UVM_NONE)
  endfunction : report_phase

endclass : uart_test