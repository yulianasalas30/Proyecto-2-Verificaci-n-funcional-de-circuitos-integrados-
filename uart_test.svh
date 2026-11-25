// -----------------------------------------------------------------------------
// uart_test.svh
// Prueba base: la única prueba del proyecto. Los casos de esquina se obtienen
// con plusargs (archivos *.args), no con pruebas nuevas.
// -----------------------------------------------------------------------------

class uart_test extends uvm_test;
  `uvm_component_utils(uart_test)

  uart_env     env;
  uart_env_cfg cfg;

  function new(string name = "uart_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction : new

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    // uart_env_cfg (Cris) contiene los sub-objetos wb, ser, mdm y scb, y es
    // el env quien los reparte a los agentes y al scoreboard.
    cfg = uart_env_cfg::type_id::create("cfg");

    if (!uvm_config_db#(virtual wb_if)::get(this, "", "wb_if", cfg.wb.vif))
      `uvm_fatal("NOVIF", "wb_if no está en uvm_config_db")
    // PEND P-05 (Cris): tipo del vif de los agentes serie y de módem.
    if (!uvm_config_db#(virtual uart_if)::get(this, "", "uart_if", cfg.ser.vif))
      `uvm_fatal("NOVIF", "uart_if no está en uvm_config_db")
    if (!uvm_config_db#(virtual uart_if)::get(this, "", "uart_if", cfg.mdm.vif))
      `uvm_fatal("NOVIF", "uart_if no está en uvm_config_db")

    cfg.parse_plusargs();
    // "env*" cubre a env y a todo lo que cuelga de él (scb, agentes, cobertura)
    uvm_config_db#(uart_env_cfg)::set(this, "env*", "cfg", cfg);
    env = uart_env::type_id::create("env", this);

    // Tiempo máximo de simulación (+UART_TIMEOUT_US).
    // PEND P-28 (Cris): este knob no está en la tabla 7 del plan.
    uvm_top.set_timeout(cfg.timeout_us * 1us, 0);
  endfunction : build_phase

  function void end_of_elaboration_phase(uvm_phase phase);
    cfg.print_knobs();
  endfunction : end_of_elaboration_phase

  task run_phase(uvm_phase phase);
    uart_main_vseq vseq;

    phase.raise_objection(this, "uart_main_vseq");

    // Después de bajar la objeción se espera un poco más para que el scoreboard
    // procese lo que todavía va con retraso (lag).
    phase.get_objection().set_drain_time(this, (cfg.scb.lag + 64) * 20ns);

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