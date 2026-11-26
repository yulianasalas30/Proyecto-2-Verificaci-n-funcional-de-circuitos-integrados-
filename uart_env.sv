// --------secuenciador virtual-------------------------------------------
//guarda los manejadores para que una secuencia virtual pueda mandar cosas a cualquiera de los tres agentes

class uart_vsequencer extends uvm_sequencer;
  `uvm_component_utils(uart_vsequencer)
  wb_sequencer wb_sqr;
  ser_sequencer ser_sqr;
  modem_sequencer mdm_sqr;
  uart_reg_block regm;
  uart_env_cfg cfg;
  uart_line_cfg line; //la misma que ve el scoreboard

function new(string name, uvm_component parent);
    super.new(name, parent);
endfunction
endclass

//----------reset del espejo del RAL-----------------------------------
//Cuando el bus entra en reset el dut vuelve a sus valores iniciales y el espejo tambien o la siguiente lectura va a dar un falso error

class uart_ral_rst extends uvm_subscriber #(wb_item);
  `uvm_component_utils(uart_ral_rst)
  uart_reg_block regm; //lo asigna el env

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void write(wb_item t);//evt_ap trae reset e int_o, importa el reset
    if (t.kind== WB_RESET && t.data[0] == 1'b1) begin
      regm.reset();
      `uvm_info("RAL_RST", "reset en el bus: espejo del RAL a valores de reset", UVM_MEDIUM)
    end
  endfunction
endclass

//----------------------------ambiente-------------------------------

class uart_env extends uvm_env;
  `uvm_component_utils(uart_env)

  uart_env_cfg cfg;
  wb_agent wb_agt;
  ser_agent ser_agt;
  modem_agent mdm_agt;
  uart_reg_block regm;
  uart_wb_adapter adapter;
  uart_reg_predictor predictor;
  uart_ral_rst ral_rst;
  uart_scoreboard scb;
  uart_coverage cov;
  uart_vsequencer vsqr;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(uart_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "uart_env no encontró uart_env_cfg")
//cada componente saca su configuracion de la config_db
//el * hace que tambien la vean los hijos (driver, monitor, secuenciador)
    uvm_config_db#(uart_wb_agent_cfg) ::set(this,"wb_agt*",  "cfg", cfg.wb);
    uvm_config_db#(uart_ser_agent_cfg) ::set(this,"ser_agt*", "cfg", cfg.ser);
    uvm_config_db#(modem_agent_cfg)::set(this, "mdm_agt*", "cfg", cfg.mdm);
    uvm_config_db#(uart_env_cfg) ::set(this, "scb","cfg", cfg);
    uvm_config_db#(uart_env_cfg) ::set(this, "cov","cfg", cfg);

    wb_agt=wb_agent ::type_id::create("wb_agt",this);
    ser_agt=ser_agent ::type_id::create("ser_agt",this);
    mdm_agt=modem_agent ::type_id::create("mdm_agt",this);
    predictor=uart_reg_predictor ::type_id::create("predictor",this);
    ral_rst=uart_ral_rst ::type_id::create("ral_rst",this);
    scb=uart_scoreboard ::type_id::create("scb",this);
    cov=uart_coverage ::type_id::create("cov",this);
    vsqr =uart_vsequencer ::type_id::create("vsqr",this);
//el RAL se crea y se arma a mano
    regm = uart_reg_block::type_id::create("regm");
    regm.build();
    regm.reset();//espejo arranca con los valores de reset
    regm.set_test_exclusions();
    adapter = uart_wb_adapter::type_id::create("adapter");
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
//------------------------------RAL-----------------------------------
//los tres mapas salen por el mismo agente wishbone
    regm.map_dlab0.set_sequencer(wb_agt.sqr, adapter);
    regm.map_dlab1.set_sequencer(wb_agt.sqr, adapter);
    regm.map_dbg.set_sequencer(wb_agt.sqr, adapter);
    regm.map_dlab0.set_auto_predict(0);
    regm.map_dlab1.set_auto_predict(0);
    regm.map_dbg.set_auto_predict(0);

    predictor.map=regm.map_dlab0;//valor inicial
    predictor.adapter=adapter;
    predictor.regm=regm;
    wb_agt.mon.ap.connect(predictor.bus_in);
    ral_rst.regm=regm;
    wb_agt.mon.evt_ap.connect(ral_rst.analysis_export);

    //--------------------------scoreboard y cobertura----------------------
    wb_agt.mon.ap.connect(scb.wb_fifo.analysis_export);
    wb_agt.mon.evt_ap.connect(scb.evt_fifo.analysis_export);
    ser_agt.ap_tx.connect(scb.ser_tx_fifo.analysis_export);   // caracteres de stx
    ser_agt.ap_rx.connect(scb.ser_rx_fifo.analysis_export);   // caracteres de srx
    mdm_agt.ap.connect(scb.mdm_fifo.analysis_export);
    scb.cov_ap.connect(cov.analysis_export);

    //------------------------secuenciador virtual-----------------
    vsqr.wb_sqr=wb_agt.sqr;
    vsqr.ser_sqr=ser_agt.sqr;
    vsqr.mdm_sqr=mdm_agt.sqr;
    vsqr.regm=regm;
    vsqr.cfg=cfg;
    vsqr.line=cfg.line;
  endfunction

endclass