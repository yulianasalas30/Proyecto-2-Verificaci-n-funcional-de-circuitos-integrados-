
class modem_item extends uvm_sequence_item;
  rand bit          cts, dsr, ri, dcd;   // entradas del DUT
  rand int unsigned delay;               // ciclos libres antes del cambio
  // Observación (monitor)
  bit               rts, dtr;            // salidas del DUT
  bit               irq;                 // int_o
  longint unsigned  stamp;               // borde en que se vio el cambio

  constraint c_soft { soft delay inside {[0:20]}; }

  `uvm_object_utils_begin(modem_item)
    `uvm_field_int(cts,   UVM_ALL_ON)
    `uvm_field_int(dsr,   UVM_ALL_ON)
    `uvm_field_int(ri,    UVM_ALL_ON)
    `uvm_field_int(dcd,   UVM_ALL_ON)
    `uvm_field_int(rts,   UVM_ALL_ON)
    `uvm_field_int(dtr,   UVM_ALL_ON)
    `uvm_field_int(irq,   UVM_ALL_ON)
    `uvm_field_int(delay, UVM_ALL_ON | UVM_NOCOMPARE)
    `uvm_field_int(stamp, UVM_ALL_ON | UVM_NOCOMPARE)
  `uvm_object_utils_end

  function new(string name = "modem_item"); super.new(name); endfunction

  function string convert2string();
    return $sformatf("@%0d cts=%0d dsr=%0d ri=%0d dcd=%0d rts=%0d dtr=%0d int_o=%0d",
                     stamp, cts, dsr, ri, dcd, rts, dtr, irq);
  endfunction
endclass

typedef uvm_sequencer #(modem_item) modem_sequencer;

// -----------------------------------------------------------------------------
class modem_driver extends uvm_driver #(modem_item);
  `uvm_component_utils(modem_driver)
  modem_agent_cfg  cfg;
  virtual modem_if vif;

  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(modem_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "modem_driver sin modem_agent_cfg")
    vif = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    vif.drv_cb.cts <= 1'b1;
    vif.drv_cb.dsr <= 1'b1;
    vif.drv_cb.ri  <= 1'b1;
    vif.drv_cb.dcd <= 1'b1;
    forever begin
      seq_item_port.get_next_item(req);
      repeat (req.delay) @(vif.drv_cb);
      vif.drv_cb.cts <= req.cts;
      vif.drv_cb.dsr <= req.dsr;
      vif.drv_cb.ri  <= req.ri;
      vif.drv_cb.dcd <= req.dcd;
      @(vif.drv_cb);
      seq_item_port.item_done();
    end
  endtask
endclass

// -----------------------------------------------------------------------------
class modem_monitor extends uvm_monitor;
  `uvm_component_utils(modem_monitor)
  modem_agent_cfg  cfg;
  virtual modem_if vif;
  virtual wb_if    irq_vif;
  uvm_analysis_port #(modem_item) ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(modem_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "modem_monitor sin modem_agent_cfg")
    vif     = cfg.vif;
    irq_vif = cfg.irq_vif;
  endfunction

  task run_phase(uvm_phase phase);
    logic [6:0] prev = 'x;
    logic [6:0] now;
    forever begin
      @(vif.mon_cb);
      now = {vif.mon_cb.cts, vif.mon_cb.dsr, vif.mon_cb.ri, vif.mon_cb.dcd,
             vif.mon_cb.rts, vif.mon_cb.dtr, irq_vif.mon_cb.irq};
      if (now !== prev) begin
        modem_item it = modem_item::type_id::create("it");
        {it.cts, it.dsr, it.ri, it.dcd, it.rts, it.dtr, it.irq} = now;
        it.stamp = vif.mon_cb.cnt;
        `uvm_info("MDM_MON", it.convert2string(), UVM_HIGH)
        ap.write(it);
        prev = now;
      end
    end
  endtask
endclass

// -----------------------------------------------------------------------------
class modem_agent extends uvm_agent;
  `uvm_component_utils(modem_agent)
  modem_agent_cfg cfg;
  modem_sequencer sqr;
  modem_driver    drv;
  modem_monitor   mon;
  uvm_analysis_port #(modem_item) ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(modem_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "modem_agent sin modem_agent_cfg")
    mon = modem_monitor::type_id::create("mon", this);
    if (cfg.is_active == UVM_ACTIVE) begin
      sqr = modem_sequencer::type_id::create("sqr", this);
      drv = modem_driver::type_id::create("drv", this);
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    mon.ap.connect(ap);
    if (cfg.is_active == UVM_ACTIVE) drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass
