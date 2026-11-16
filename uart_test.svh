//----------------
//Prueb base
//----------------

class uart_test extends uvm_test;

  `uvm_component_utils(uart_test)

  uart_env     env;
  uart_env_cfg cfg;

  function new(string name = "uart_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction : new

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    cfg = uart_env_cfg::type_id::create("cfg");
    //REVISAR bien si es wb_if
    if (!uvm_config_db#(virtual wb_if)::get(this, "", "wb_if", cfg.wb.vif))
      `uvm_fatal("NOVIF", "wb_if no esta en el uvm_config_db")
    if (!uvm_config_db#(virtual uart_if)::get(this, "", "uart_if", cfg.uart.vif))
      `uvm_fatal("NOVIF", "uart_if no esta en el uvm_config_db")    

    cfg.parse_args();
    uvm_config_db#(uart_env_cfg)::set(this, "env", "cfg", cfg);
    env = uart_env::type_id::create("env", this);
    uvm_top.set_timeout(cfg.stim.timeout_us * 1us, 0);
   endfunction 

   function void end_of_elaboration_phase(uvm_phase phase);
    cfg.print_knobs();
   endfunction

   task run_phase(uv,m_phase phase);
//verificar esta parte 
   endtask

   function void report_phase(uvm_phase phase);
    uvm_report_server svr = uvm_report_server::get_server();
    int num = svr.get_severity_count(UVM_ERROR) + svr.get_severity_count(UVM_FATAL);
    if (num == 0) `uvm_info("Result", "**Paso prueba**", UVM_NONE)
    else          `uvm_info("Result", $sformatf("**Falló la prueba con %0d errores**", num))
   endfunction

endclass 