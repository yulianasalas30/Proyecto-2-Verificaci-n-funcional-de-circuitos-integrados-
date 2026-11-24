//el agente wb tiene tanto monitor, como driver y item, el agente lo junta todo 
typedef enum {WB_BUS, WB_RESET, WB_IRQ} wb_kind_e;

//-------------------------Item-----------------------------------------
class wb_item extends uvm_sequence_item;
  rand wb_kind_e kind;
  rand bit we; 
  rand bit [`UART_ADDR_WIDTH-1:0] adr;
  rand bit [3:0] sel;
  rand bit [`UART_DATA_WIDTH-1:0] data;        
  rand int unsigned delay;      
  rand int unsigned rst_cycles;  
  longint unsigned stamp;

  //Valores "normales" si la secuencia no pide otra cosa
  constraint c_soft {
    soft kind ==WB_BUS;
    soft delay inside {[0:3]};
    soft rst_cycles inside {[2:10]};
  }

  `uvm_object_utils_begin(wb_item)
    `uvm_field_enum(wb_kind_e, kind, UVM_ALL_ON)
    `uvm_field_int(we,UVM_ALL_ON)
    `uvm_field_int(adr,UVM_ALL_ON)
    `uvm_field_int(sel,UVM_ALL_ON)
    `uvm_field_int(data,UVM_ALL_ON)
    `uvm_field_int(delay,UVM_ALL_ON | UVM_NOCOMPARE)
    `uvm_field_int(stamp,UVM_ALL_ON | UVM_NOCOMPARE)
  `uvm_object_utils_end

  function new(string name = "wb_item");
    super.new(name);
  endfunction

  //sel legal, un solo bit en 1, o 1111 como lectura debug
  function bit sel_legal();
    return $onehot(sel) || (sel==4'b1111);
  endfunction

  //Registro al que llega el acceso
  function bit [`UART_ADDR_WIDTH-1:0] reg_addr();
    bit [1:0] lsb;
    case (sel)
      4'b1000:lsb=2'd0;
      4'b0100:lsb=2'd1;
      4'b0010:lsb=2'd2;
      4'b0001:lsb=2'd3;
      default: lsb=2'd0;
    endcase
    return {adr[`UART_ADDR_WIDTH-1:2], lsb};
  endfunction

  //El byte que de verdad le importa al registro
  //Con sel ilegal el RTL toma el carril [7:0], asi que hacemos lo mismo
  function bit [7:0] byte_data();
    case (sel)
      4'b1000: return data[31:24];
      4'b0100: return data[23:16];
      4'b0010: return data[15:8];
      default: return data[7:0];
    endcase
  endfunction

  function string convert2string();
    case (kind)
      WB_BUS:
        return $sformatf("@%0d %s adr=%0d sel=%04b reg=%0d byte=0x%02h (bus=0x%08h)",
                         stamp, we ? "WR" : "RD", adr, sel, reg_addr(), byte_data(), data);
      WB_RESET: return $sformatf("@%0d RESET rst=%0d", stamp, data[0]);
      WB_IRQ:   return $sformatf("@%0d int_o=%0d", stamp, data[0]);
      default:  return "???";
    endcase
  endfunction

endclass


//-----------------------------driver----------------------------------------------------------------
typedef uvm_sequencer #(wb_item) wb_sequencer;

class wb_driver extends uvm_driver #(wb_item);
  `uvm_component_utils(wb_driver)
  uart_wb_agent_cfg cfg;
  virtual wb_if     vif;
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(uart_wb_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "wb_driver no encontró uart_wb_agent_cfg")
    vif = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    bus_idle();
    do_reset(5);//reset inicial 

    forever begin
      seq_item_port.get_next_item(req);
      repeat (req.delay + $urandom_range(cfg.gap_max)) @(vif.drv_cb);

      case (req.kind)
        WB_BUS:   do_bus(req);
        WB_RESET: do_reset(req.rst_cycles);
        default:  `uvm_warning("WB_DRV", "item con kind que el driver no maneja, se ignora")
      endcase

      seq_item_port.item_done();
    end
  endtask

  //el bus quieto, el Dut NO deberia hacer  nada asi como esta 
  task bus_idle();
    vif.drv_cb.cyc <= 1'b0;
    vif.drv_cb.stb <= 1'b0;
    vif.drv_cb.we  <= 1'b0;
    vif.drv_cb.sel <= 4'b0000;
  endtask

  //wb_rst_i es activo en alto y asncrono
  task do_reset(int unsigned n);
    @(vif.drv_cb);
    bus_idle();
    vif.drv_cb.rst <= 1'b1;
    repeat (n) @(vif.drv_cb);
    vif.drv_cb.rst <= 1'b0;
    repeat (2) @(vif.drv_cb); //le damos un par de ciclos para que el dut arranque
  endtask

  task do_bus(wb_item it);
    int unsigned espera = 0;
    bit [31:0]   palabra;
    //En escritura los carriles que sel no usa se llenan con basura
    //al dut no le deberia importar y de paso ayuda al toggle de wb_dat_i
    palabra = it.data;
    if (it.we) begin
      for (int b = 0; b < 4; b++)
        if (!it.sel[b]) palabra[8*b +: 8] = $urandom_range(255);
    end else begin
      palabra = '0;
    end

    @(vif.drv_cb);
    vif.drv_cb.cyc<= 1'b1;
    vif.drv_cb.stb<= 1'b1;
    vif.drv_cb.we <= it.we;
    vif.drv_cb.adr<= it.adr;
    vif.drv_cb.sel<= it.sel;
    vif.drv_cb.dat_m2s<= palabra;

//No suponemos latencia fija (el rtl tarda 2 ciclos, pero mejor no depender de eso
do begin
    @(vif.drv_cb);
    espera++;
    if (espera > 1000)
        `uvm_fatal("WB_DRV", $sformatf("sin ack despues de 1000 ciclos: %s", it.convert2string()))
    end while (vif.drv_cb.ack !== 1'b1);
    //en lectura devolvemos la palabra completa
    //el adaptador del RAL saca el byte que corresponde con byte_data
    if (!it.we) it.data = vif.drv_cb.dat_s2m;
    it.stamp = vif.drv_cb.cnt;
    bus_idle();
  endtask
endclass


//--------------------------------monitor-----------------------------------------------------------
class wb_monitor extends uvm_monitor;
  `uvm_component_utils(wb_monitor)
  uart_wb_agent_cfg cfg;
  virtual wb_if vif;

  uvm_analysis_port #(wb_item) ap; //transferencias va a predictor, scoreboard, cobertura
  uvm_analysis_port #(wb_item) evt_ap; //reset e int_o va a scoreboard

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap= new("ap", this);
    evt_ap= new("evt_ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(uart_wb_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "wb_monitor no encontró uart_wb_agent_cfg")
    vif= cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    logic rst_ant = 1'bx;
    logic irq_ant = 1'bx;

    forever begin
      @(vif.mon_cb);
      if (vif.mon_cb.rst !== rst_ant) begin //reset
        wb_item e = wb_item::type_id::create("rst");
        e.kind= WB_RESET;
        e.data= vif.mon_cb.rst;
        e.stamp= vif.mon_cb.cnt;
        evt_ap.write(e);
        rst_ant = vif.mon_cb.rst;
      end
      if (vif.mon_cb.rst !== 1'b0) continue; // en reset no hay nada más que ver

      if (vif.mon_cb.irq !== irq_ant) begin
        wb_item e = wb_item::type_id::create("irq");
        e.kind  = WB_IRQ;
        e.data  = vif.mon_cb.irq;
        e.stamp = vif.mon_cb.cnt - 1;
        evt_ap.write(e);
        irq_ant = vif.mon_cb.irq;
      end
      // transferencia, termina en el ciclo en que se ve el ack
      if (vif.mon_cb.cyc && vif.mon_cb.stb && vif.mon_cb.ack) begin
        wb_item t= wb_item::type_id::create("t");
        t.kind= WB_BUS;
        t.we= vif.mon_cb.we;
        t.adr= vif.mon_cb.adr;
        t.sel= vif.mon_cb.sel;
        t.data= vif.mon_cb.we ? vif.mon_cb.dat_m2s : vif.mon_cb.dat_s2m;
        t.stamp= vif.mon_cb.cnt;
        `uvm_info("WB_MON", t.convert2string(), UVM_HIGH)
        ap.write(t);
      end
    end
  endtask
endclass

//-------------------------------------------agente-----------------------------------------------------
class wb_agent extends uvm_agent;
  `uvm_component_utils(wb_agent)
  uart_wb_agent_cfg cfg;
  wb_sequencer sqr;
  wb_driver drv;
  wb_monitor mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(uart_wb_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG","wb_agent no encontró uart_wb_agent_cfg")

    mon = wb_monitor::type_id::create("mon", this);
    if (cfg.is_active == UVM_ACTIVE) begin
      sqr= wb_sequencer::type_id::create("sqr", this);
      drv= wb_driver::type_id::create("drv", this);
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    if (cfg.is_active== UVM_ACTIVE)
      drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass