
class ser_item extends uvm_sequence_item;
  rand bit [7:0]   data;            // estimulo: carácter que se envía por srx
  // observación 
  bit              parity_err;      // el bit de paridad no coincide
  bit              frame_err;       // el bit de parada no llegó en 1
  longint unsigned start_edge;      // borde en que se ve el bit de inicio
  longint unsigned end_edge;        // borde en que se muestrea el bit de parada

  `uvm_object_utils_begin(ser_item)
    `uvm_field_int(data, UVM_ALL_ON)
    `uvm_field_int(parity_err, UVM_ALL_ON)
    `uvm_field_int(frame_err, UVM_ALL_ON)
    `uvm_field_int(end_edge, UVM_ALL_ON | UVM_NOCOMPARE)
  `uvm_object_utils_end

  function new(string name = "ser_item"); super.new(name); endfunction
  function string convert2string();
    return $sformatf("@%0d dato=0x%02h paridad_err=%0d trama_err=%0d",
                     end_edge, data, parity_err, frame_err);
  endfunction
endclass

typedef uvm_sequencer #(ser_item) ser_sequencer;

// -----------------------------------------------------------------------------
class ser_driver extends uvm_driver #(ser_item);
  `uvm_component_utils(ser_driver)
  uart_ser_agent_cfg  cfg;
  virtual uart_ser_if vif;

  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(uart_ser_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "ser_driver sin uart_ser_agent_cfg")
    vif = cfg.vif;
  endfunction

  // mantiene un valor en srx durante un bit
  task send_bit(bit b);
    vif.drv_cb.srx <= b;
    repeat (16 * cfg.dl) @(vif.drv_cb);
  endtask

  task send_char(bit [7:0] d);
    bit par = !cfg.eps;
    send_bit(1'b0);                                   // inicio
    for (int i = 0; i < cfg.nbits; i++) begin         // datos, LSB primero
      send_bit(d[i]);
      par ^= d[i];
    end
    if (cfg.pen) send_bit(par);                       // paridad
    send_bit(1'b1);                                   // parada
    // segundo bit de parada: medio bit mas si el carácter es de 5 bits (1,5).
    if (cfg.stb) repeat ((cfg.nbits == 5 ? 8 : 16) * cfg.dl) @(vif.drv_cb);
  endtask

  task run_phase(uvm_phase phase);
    vif.drv_cb.srx <= 1'b1;                           // línea en reposo
    forever begin
      seq_item_port.get_next_item(req);
      repeat ($urandom_range(cfg.gap_max) * 16 * cfg.dl) @(vif.drv_cb);
      send_char(req.data);
      seq_item_port.item_done();
    end
  endtask
endclass

// -----------------------------------------------------------------------------
// monitor de una línea serie. Las dos clases de abajo eligen cuál línea.
class ser_monitor extends uvm_monitor;
  `uvm_component_utils(ser_monitor)
  uart_ser_agent_cfg  cfg;
  virtual uart_ser_if vif;
  uvm_analysis_port #(ser_item) ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(uart_ser_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "ser_monitor sin uart_ser_agent_cfg")
    vif = cfg.vif;
  endfunction

  // linea que observa este monitor.
  virtual function logic line();
    return vif.mon_cb.srx;
  endfunction

  function void emit(ser_item it);
    `uvm_info("SER_MON", it.convert2string(), UVM_HIGH)
    ap.write(it);
  endfunction

  task run_phase(uvm_phase phase);
    ser_item     it;
    int unsigned b;        // ciclos de clk por bit
    bit          par;
    forever begin
      @(vif.mon_cb);
      if (line() !== 1'b0) continue;                  // espera el bit de inicio
      it = ser_item::type_id::create("it");
      it.start_edge = vif.mon_cb.cnt;
      b = 16 * cfg.dl;
      repeat (b / 2) @(vif.mon_cb);                   // centro del bit de inicio
      if (line() !== 1'b0) continue;                  // no era un bit de inicio
      par = !cfg.eps;
      for (int i = 0; i < cfg.nbits; i++) begin       // datos, LSB primero
        repeat (b) @(vif.mon_cb);
        it.data[i] = line();
        par ^= it.data[i];
      end
      if (cfg.pen) begin                              // paridad
        repeat (b) @(vif.mon_cb);
        it.parity_err = (line() !== par);
      end
      repeat (b) @(vif.mon_cb);                       // parada
      it.frame_err = (line() !== 1'b1);
      it.end_edge  = vif.mon_cb.cnt;
      emit(it);
    end
  endtask
endclass

// monitor de stx_pad_o: lo que transmite el DUT.
class ser_tx_monitor extends ser_monitor;
  `uvm_component_utils(ser_tx_monitor)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  virtual function logic line();
    return vif.mon_cb.stx;
  endfunction
endclass

// monitor de srx_pad_i: lo que recibe el DUT.
class ser_rx_monitor extends ser_monitor;
  `uvm_component_utils(ser_rx_monitor)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
endclass

// -----------------------------------------------------------------------------
class ser_agent extends uvm_agent;
  `uvm_component_utils(ser_agent)
  uart_ser_agent_cfg cfg;
  ser_sequencer      sqr;
  ser_driver         drv;
  ser_tx_monitor     tx_mon;
  ser_rx_monitor     rx_mon;
  uvm_analysis_port #(ser_item) ap_tx;   // caracteres vistos en stx
  uvm_analysis_port #(ser_item) ap_rx;   // caracteres vistos en srx

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap_tx = new("ap_tx", this);
    ap_rx = new("ap_rx", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(uart_ser_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "ser_agent sin uart_ser_agent_cfg")
    tx_mon = ser_tx_monitor::type_id::create("tx_mon", this);
    rx_mon = ser_rx_monitor::type_id::create("rx_mon", this);
    if (cfg.is_active == UVM_ACTIVE) begin
      sqr = ser_sequencer::type_id::create("sqr", this);
      drv = ser_driver::type_id::create("drv", this);
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    tx_mon.ap.connect(ap_tx);
    rx_mon.ap.connect(ap_rx);
    if (cfg.is_active == UVM_ACTIVE) drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass
