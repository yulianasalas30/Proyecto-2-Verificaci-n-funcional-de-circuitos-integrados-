class uart_reg_rbr extends uvm_reg;
  `uvm_object_utils(uart_reg_rbr)
  uvm_reg_field data;
  function new(string name = "rbr"); super.new(name, 8, UVM_NO_COVERAGE); endfunction
  virtual function void build();
    data=uvm_reg_field::type_id::create("data");
    data.configure(this, 8, 0, "RO", 1, 8'h00, 0, 0, 0); //sale de la FIFO RX, sin reset
  endfunction
endclass

class uart_reg_thr extends uvm_reg;
  `uvm_object_utils(uart_reg_thr)
  rand uvm_reg_field data;
  function new(string name = "thr"); super.new(name, 8, UVM_NO_COVERAGE); endfunction
  virtual function void build();
    data =uvm_reg_field::type_id::create("data");
    data.configure(this, 8, 0, "WO", 0, 8'h00, 0, 1, 0); //entra a la FIFO TX
  endfunction
endclass

class uart_reg_ier extends uvm_reg;
  `uvm_object_utils(uart_reg_ier)
  rand uvm_reg_field rda, thre, rls, ms;
  uvm_reg_field rsv;
  function new(string name = "ier"); super.new(name, 8, UVM_NO_COVERAGE); endfunction
  virtual function void build();
    rda= uvm_reg_field::type_id::create("rda");
    thre= uvm_reg_field::type_id::create("thre");
    rls =uvm_reg_field::type_id::create("rls");
    ms=uvm_reg_field::type_id::create("ms");
    rsv= uvm_reg_field::type_id::create("rsv");
    rda.configure(this, 1, 0, "RW", 0, 1'b0, 1, 1, 0); //datos y timeout
    thre.configure(this, 1, 1, "RW", 0, 1'b0, 1, 1, 0);
    rls.configure(this, 1, 2, "RW", 0, 1'b0, 1, 1, 0);
    ms.configure(this, 1, 3, "RW", 0, 1'b0, 1, 1, 0);
    rsv.configure(this, 4, 4, "RO", 0, 4'h0, 1, 0, 0);//el RTL guarda solo 4 bits
  endfunction
endclass

class uart_reg_iir extends uvm_reg;
  `uvm_object_utils(uart_reg_iir)
  uvm_reg_field ip, id, rsv, fifoen;
  function new(string name = "iir"); super.new(name, 8, UVM_NO_COVERAGE); endfunction
  virtual function void build();
    ip= uvm_reg_field::type_id::create("ip");
    id= uvm_reg_field::type_id::create("id");
    rsv= uvm_reg_field::type_id::create("rsv");
    fifoen= uvm_reg_field::type_id::create("fifoen");
    // Todo lo cambia el hardware
    // la limpia, pero eso lo lleva el scoreboard
    ip.configure(this,1, 0, "RO", 1, 1'b1,  1,0,0);  
    id.configure(this,3,1, "RO", 1, 3'b000, 1, 0,0);
    rsv.configure(this, 2,4, "RO", 0, 2'b00, 1, 0, 0);
    fifoen.configure(this, 2, 6, "RO",0, 2'b11, 1,0,0); 
  endfunction
endclass

class uart_reg_fcr extends uvm_reg;
  `uvm_object_utils(uart_reg_fcr)
  rand uvm_reg_field rsv0, rxclr, txclr, rsv, tl;
  function new(string name = "fcr"); super.new(name, 8, UVM_NO_COVERAGE); endfunction
  virtual function void build();
    rsv0=uvm_reg_field::type_id::create("rsv0");
    rxclr=uvm_reg_field::type_id::create("rxclr");
    txclr=uvm_reg_field::type_id::create("txclr");
    rsv= uvm_reg_field::type_id::create("rsv");
    tl= uvm_reg_field::type_id::create("tl");
    rsv0 .configure(this,1, 0, "WO", 0, 1'b0,1, 0,0);
    rxclr.configure(this, 1,1, "WO", 1, 1'b0,1, 1,0);
    txclr.configure(this, 1,2, "WO", 1, 1'b0, 1, 1, 0);
    rsv.configure(this,3,3, "WO", 0, 3'b000, 1, 0, 0);
    tl.configure(this,2, 6, "WO", 0, 2'b11, 1, 1, 0);  // reset 
  endfunction
endclass

class uart_reg_lcr extends uvm_reg;
  `uvm_object_utils(uart_reg_lcr)
  rand uvm_reg_field wls, stb, pen, eps, sp, bc, dlab;
  function new(string name = "lcr"); super.new(name, 8, UVM_NO_COVERAGE); endfunction
  virtual function void build();
    wls=uvm_reg_field::type_id::create("wls");
    stb=uvm_reg_field::type_id::create("stb");
    pen=uvm_reg_field::type_id::create("pen");
    eps=uvm_reg_field::type_id::create("eps");
    sp=uvm_reg_field::type_id::create("sp");
    bc=uvm_reg_field::type_id::create("bc");
    dlab=uvm_reg_field::type_id::create("dlab");
    wls.configure(this,2, 0, "RW", 0, 2'b11,1, 1,0); // reset 
    stb.configure(this,1, 2, "RW", 0, 1'b0, 1, 1,0);
    pen.configure(this,1, 3, "RW", 0, 1'b0, 1, 1,0);
    eps.configure(this,1, 4, "RW", 0, 1'b0, 1, 1,0);
    sp.configure(this,1, 5, "RW", 0, 1'b0,1, 1,0);
    bc.configure(this,1, 6, "RW", 0, 1'b0,1, 1,0);
    dlab.configure(this, 1, 7, "RW", 0, 1'b0,1, 1, 0);
  endfunction
endclass

class uart_reg_mcr extends uvm_reg;
  `uvm_object_utils(uart_reg_mcr)
  rand uvm_reg_field dtr, rts, out1, out2, loop;
  uvm_reg_field rsv;
  function new(string name = "mcr"); super.new(name, 8, UVM_NO_COVERAGE); endfunction
  virtual function void build();
    dtr=uvm_reg_field::type_id::create("dtr");
    rts=uvm_reg_field::type_id::create("rts");
    out1=uvm_reg_field::type_id::create("out1");
    out2=uvm_reg_field::type_id::create("out2");
    loop=uvm_reg_field::type_id::create("loop");
    rsv= uvm_reg_field::type_id::create("rsv");
    dtr.configure(this, 1,0, "WO", 0, 1'b0, 1, 1, 0);
    rts.configure(this,1,1, "WO", 0, 1'b0, 1, 1, 0);
    out1.configure(this,1,2, "WO", 0, 1'b0,1, 1, 0);
    out2.configure(this, 1,3, "WO", 0, 1'b0,1, 1, 0);
    loop.configure(this,1,4, "WO", 0, 1'b0,1, 1, 0);
    rsv.configure(this, 3,5, "WO", 0, 3'b000, 1, 0, 0);
  endfunction
endclass

class uart_reg_lsr extends uvm_reg;
  `uvm_object_utils(uart_reg_lsr)
  uvm_reg_field dr, oe, pe, fe, bi, thre, temt, ei;
  function new(string name = "lsr"); super.new(name, 8, UVM_NO_COVERAGE); endfunction
  virtual function void build();
    dr=uvm_reg_field::type_id::create("dr");
    oe=uvm_reg_field::type_id::create("oe");
    pe=uvm_reg_field::type_id::create("pe");
    fe=uvm_reg_field::type_id::create("fe");
    bi=uvm_reg_field::type_id::create("bi");
    thre=uvm_reg_field::type_id::create("thre");
    temt=uvm_reg_field::type_id::create("temt");
    ei= uvm_reg_field::type_id::create("ei");
    dr.configure(this, 1,0,"RO", 1, 1'b0,1, 0,0);
    oe.configure(this,1,1,"RC", 1, 1'b0, 1, 0,0);
    pe.configure(this,1,2,"RC", 1,1'b0, 1, 0,0);
    fe.configure(this, 1, 3,"RC", 1, 1'b0, 1,0,0);
    bi.configure(this, 1, 4, "RC", 1, 1'b0, 1, 0,0);
    thre.configure(this, 1, 5,"RO", 1, 1'b1, 1, 0,0);//reset da TX vacia
    temt.configure(this,1, 6,"RO", 1, 1'b1, 1, 0,0);
    ei.configure(this, 1,7,"RC", 1, 1'b0, 1,0, 0);
  endfunction
endclass

class uart_reg_msr extends uvm_reg;
  `uvm_object_utils(uart_reg_msr)
  uvm_reg_field dcts, ddsr, teri, ddcd, cts, dsr, ri, dcd;
  function new(string name = "msr"); super.new(name, 8, UVM_NO_COVERAGE); endfunction
  virtual function void build();
    dcts= uvm_reg_field::type_id::create("dcts");
    ddsr =uvm_reg_field::type_id::create("ddsr");
    teri= uvm_reg_field::type_id::create("teri");
    ddcd =uvm_reg_field::type_id::create("ddcd");
    cts  =uvm_reg_field::type_id::create("cts");
    dsr= uvm_reg_field::type_id::create("dsr");
    ri= uvm_reg_field::type_id::create("ri");
    dcd = uvm_reg_field::type_id::create("dcd");
    dcts.configure(this,1,0,"RC",1, 1'b0, 1,0,0);
    ddsr.configure(this, 1,1, "RC",1, 1'b0, 1,0,0);
    teri.configure(this, 1,2, "RC", 1, 1'b0, 1,0, 0);
    ddcd.configure(this,1,3, "RC", 1, 1'b0, 1, 0,0);
    cts .configure(this, 1,4, "RO", 1, 1'b0, 0,0, 0);
    dsr.configure(this, 1,5, "RO", 1, 1'b0, 0,0, 0);
    ri.configure(this, 1,6, "RO", 1, 1'b0, 0, 0,0);
    dcd.configure(this, 1,7, "RO", 1, 1'b0, 0,0,0);
  endfunction
endclass


class uart_reg_rw8 extends uvm_reg;
  `uvm_object_utils(uart_reg_rw8)
  rand uvm_reg_field data;
  function new(string name = "rw8"); super.new(name, 8, UVM_NO_COVERAGE); endfunction
  virtual function void build();
    data= uvm_reg_field::type_id::create("data");
    data.configure(this, 8, 0, "RW", 0, 8'h00, 1, 1, 0);
  endfunction
endclass


//--------------------------------registros de debug------------------------------------
class uart_reg_debug1 extends uvm_reg;
  `uvm_object_utils(uart_reg_debug1)
  uvm_reg_field lsr, ier, iir, lcr, msr;
  function new(string name = "debug1"); super.new(name, 32, UVM_NO_COVERAGE); endfunction
  virtual function void build();
    lsr=uvm_reg_field::type_id::create("lsr");
    ier=uvm_reg_field::type_id::create("ier");
    iir=uvm_reg_field::type_id::create("iir");
    lcr=uvm_reg_field::type_id::create("lcr");
    msr=uvm_reg_field::type_id::create("msr");
    // Copia de otros registros
    lsr.configure(this, 8, 0, "RO", 1, 8'h60, 1, 0,0);
    ier.configure(this, 4,8, "RO", 1, 4'h0, 1, 0, 0);
    iir.configure(this, 4,12, "RO", 1, 4'h1, 1, 0,0);
    lcr.configure(this, 8, 16, "RO", 1, 8'h03, 1, 0, 0);
    msr.configure(this, 8, 24, "RO", 1, 8'h00, 0, 0, 0); 
  endfunction
endclass

class uart_reg_debug2 extends uvm_reg;
  `uvm_object_utils(uart_reg_debug2)
  uvm_reg_field tstate, tf_count, rstate, rf_count, mcr, fcr, rsv;
  function new(string name = "debug2"); super.new(name, 32, UVM_NO_COVERAGE); endfunction
  virtual function void build();
    tstate= uvm_reg_field::type_id::create("tstate");
    tf_count= uvm_reg_field::type_id::create("tf_count");
    rstate= uvm_reg_field::type_id::create("rstate");
    rf_count= uvm_reg_field::type_id::create("rf_count");
    mcr= uvm_reg_field::type_id::create("mcr");
    fcr= uvm_reg_field::type_id::create("fcr");
    rsv= uvm_reg_field::type_id::create("rsv");
    tstate.configure(this, 3,0, "RO", 1, 3'd0, 1,0,0);
    tf_count.configure(this, 5,3, "RO", 1, 5'd0, 1, 0,0);
    rstate.configure(this, 4,8, "RO", 1, 4'd0,  1,0, 0);
    rf_count.configure(this, 5,12, "RO", 1, 5'd0, 1, 0,0);
    mcr.configure(this, 5,17, "RO", 1, 5'd0, 1, 0,0);
    fcr.configure(this, 2,22, "RO", 1, 2'b11,1, 0,0);
    rsv.configure(this, 8,24, "RO", 0, 8'h00,1, 0, 0);
  endfunction
endclass

//-----------------------------------bloque-------------------------------------

class uart_reg_block extends uvm_reg_block;
  `uvm_object_utils(uart_reg_block)

  uart_reg_rbr rbr;
  rand uart_reg_thr thr;
  rand uart_reg_ier ier;
  uart_reg_iir iir;
  rand uart_reg_fcr fcr;
  rand uart_reg_lcr lcr;
  rand uart_reg_mcr mcr;
  uart_reg_lsr lsr;
  uart_reg_msr msr;
  rand uart_reg_rw8 scr;
  rand uart_reg_rw8 dll;
  rand uart_reg_rw8 dlm;
  uart_reg_debug1 debug1;
  uart_reg_debug2 debug2;
  uvm_reg_map map_dlab0;
  uvm_reg_map map_dlab1;
  uvm_reg_map map_dbg;

  function new(string name = "uart_reg_block");
    super.new(name, UVM_NO_COVERAGE);
  endfunction

virtual function void build();
rbr= uart_reg_rbr ::type_id::create("rbr");
thr= uart_reg_thr ::type_id::create("thr");
ier= uart_reg_ier ::type_id::create("ier");
iir= uart_reg_iir ::type_id::create("iir");
fcr= uart_reg_fcr ::type_id::create("fcr");
lcr= uart_reg_lcr ::type_id::create("lcr");
mcr= uart_reg_mcr ::type_id::create("mcr");
lsr= uart_reg_lsr ::type_id::create("lsr");
msr= uart_reg_msr ::type_id::create("msr");
scr= uart_reg_rw8 ::type_id::create("scr");
dll= uart_reg_rw8 ::type_id::create("dll");
dlm= uart_reg_rw8 ::type_id::create("dlm");
debug1=uart_reg_debug1::type_id::create("debug1");
debug2= uart_reg_debug2::type_id::create("debug2");

rbr.configure(this);rbr.build();
thr.configure(this);thr.build();
ier.configure(this);ier.build();
iir.configure(this); iir.build();
fcr.configure(this);fcr.build();
lcr.configure(this);lcr.build();
mcr.configure(this); mcr.build();
lsr.configure(this);lsr.build();
msr.configure(this);msr.build();
scr.configure(this);scr.build();
dll.configure(this); dll.build();
dlm.configure(this);dlm.build();
debug1.configure(this); debug1.build();
debug2.configure(this); debug2.build();

//-----------------------------mapas------------------------------------------
map_dlab0 = create_map("map_dlab0", 'h0, 1, UVM_LITTLE_ENDIAN, 1);
map_dlab1 = create_map("map_dlab1", 'h0, 1, UVM_LITTLE_ENDIAN, 1);
map_dbg   = create_map("map_dbg",   'h0, 4, UVM_LITTLE_ENDIAN, 1);
default_map = map_dlab0;

//dlab=0
 map_dlab0.add_reg(rbr, 'h0, "RO");
map_dlab0.add_reg(thr, 'h0, "WO");
map_dlab0.add_reg(ier, 'h1, "RW");
add_common_regs(map_dlab0);

//dlab= 1
map_dlab1.add_reg(dll, 'h0, "RW");
map_dlab1.add_reg(dlm, 'h1, "RW");
add_common_regs(map_dlab1);

//debug 32 bits
map_dbg.add_reg(debug1, 'h8, "RO");
map_dbg.add_reg(debug2, 'hC, "RO");

//--------------------puerta trasera-----------------------
    add_hdl_path("tb_top.dut");
    ier.add_hdl_path_slice("regs.ier",0, 4);
    iir.add_hdl_path_slice("regs.iir",0, 4);
    fcr.add_hdl_path_slice("regs.fcr",6, 2);
    lcr.add_hdl_path_slice("regs.lcr",0, 8);
    mcr.add_hdl_path_slice("regs.mcr",0, 5);
    lsr.add_hdl_path_slice("regs.lsr",0, 8); 
    msr.add_hdl_path_slice("regs.msr",0, 8);
    scr.add_hdl_path_slice("regs.scratch",0, 8);
    dll.add_hdl_path_slice("regs.dl[7:0]",0,8);
    dlm.add_hdl_path_slice("regs.dl[15:8]",0, 8);
    debug1.add_hdl_path_slice("regs.lsr",0,8);
    debug1.add_hdl_path_slice("regs.ier",8, 4);
    debug1.add_hdl_path_slice("regs.iir",12,4);
    debug1.add_hdl_path_slice("regs.lcr",16,8);
    debug1.add_hdl_path_slice("regs.msr",24, 8);
    debug2.add_hdl_path_slice("regs.tstate",0,3);
    debug2.add_hdl_path_slice("regs.tf_count",3, 5);
    debug2.add_hdl_path_slice("regs.rstate",8, 4);
    debug2.add_hdl_path_slice("regs.rf_count",12, 5);
    debug2.add_hdl_path_slice("regs.mcr",17, 5);
    debug2.add_hdl_path_slice("regs.fcr",22, 2);

    lock_model();
  endfunction

//Los registros que no dependen de DLAB van en los dos mapas
  local function void add_common_regs(uvm_reg_map m);
    m.add_reg(iir,'h2, "RO");
    m.add_reg(fcr,'h2, "WO");
    m.add_reg(lcr,'h3, "RW");
    m.add_reg(mcr,'h4, "WO");
    m.add_reg(lsr,'h5, "RO");
    m.add_reg(msr,'h6, "RO");
    m.add_reg(scr,'h7, "RW");
  endfunction

//mapa que toca segun el DLAB que tiene el espejo de LCR
  function uvm_reg_map map_actual();
    return lcr.dlab.get_mirrored_value() ? map_dlab1 : map_dlab0;
  endfunction


  //DLL y DLM salen porque las secuencias de UVM no ponen DLAB=1 antes de usar map_dlab1
  //y terminarian escribiendo THR e IER, se prueban a mano en uart_ral_check_vseq
  function void set_test_exclusions();
    uvm_reg sin_pruebas[$] = '{thr, fcr, mcr, rbr, iir, lsr, msr, debug1, debug2, dll, dlm};
    foreach (sin_pruebas[i])
      uvm_resource_db#(bit)::set({"REG::", sin_pruebas[i].get_full_name()}, "NO_REG_TESTS", 1);
  endfunction

endclass


//----------------------------adaptador-----------------------------------------------------------
//del ral al bus va el registro r (8 bits)
//el DEBUG (32 bits) 
//bus al RAL se usa reg_addr y byte_data del wb_item, que decodifican igual que uart_wb
class uart_wb_adapter extends uvm_reg_adapter;
  `uvm_object_utils(uart_wb_adapter)

  function new(string name = "uart_wb_adapter");
    super.new(name);
    supports_byte_enable= 0;
    provides_responses= 0;//el driver deja el dato leido en el mismo item
  endfunction

  virtual function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
    wb_item it = wb_item::type_id::create("ral_it");
    it.kind= WB_BUS;
    it.we= (rw.kind == UVM_WRITE);
    it.adr= rw.addr[`UART_ADDR_WIDTH-1:0];
    it.delay= 0; //el driver ya mete su espera al azar

    if (rw.n_bits== 32) begin
      it.sel= 4'b1111;
      it.data= rw.data[31:0];
    end else begin
      it.sel= 4'b1000 >> rw.addr[1:0];
      it.data= '0;
      it.data[8*(3-rw.addr[1:0]) +: 8] = rw.data[7:0];
    end
    return it;
  endfunction

  virtual function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
    wb_item it;
    if (!$cast(it, bus_item)) begin
      `uvm_fatal("ADAPTER", "bus2reg recibió algo que no es wb_item")
      return;
    end
    rw.kind= it.we ? UVM_WRITE : UVM_READ;
    rw.status = UVM_IS_OK;
    if (it.sel== 4'b1111) begin
      rw.addr= it.adr;
      rw.data= it.data;
      rw.n_bits= 32;
    end else begin
      rw.addr= it.reg_addr();
      rw.data= it.byte_data();
      rw.n_bits= 8;
    end
  endfunction

endclass


//------------------------------------------predictor --------------------------------
//antes de cada transaccion elige el mapa
//RAL no puede entender el sel ilegal o direcciones sin registro

class uart_reg_predictor extends uvm_reg_predictor #(wb_item);
  `uvm_component_utils(uart_reg_predictor)
  uart_reg_block regm; // lo asigna el env
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void write(wb_item tr);
    if (tr.kind != WB_BUS) return;
    if (tr.sel == 4'b1111) begin
      if (tr.adr != 8 && tr.adr != 12) return;
      map= regm.map_dbg;
    end else begin
      if (!$onehot(tr.sel)) return; //sel ilegal
      if (tr.reg_addr() > 7)  return; //direccion sin registro
      map= regm.map_actual();
    end
    super.write(tr);
  endfunction

endclass