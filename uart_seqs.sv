//-----------------------------secuencia base ----------------------------------
class uart_base_vseq extends uvm_sequence;
  `uvm_object_utils(uart_base_vseq)
  `uvm_declare_p_sequencer(uart_vsequencer)

  uart_reg_block regm;
  uart_env_cfg cfg;
  uart_line_cfg line;
  virtual wb_if vif;
  uvm_status_e st;

  semaphore llave;

  function new(string name = "uart_base_vseq");
    super.new(name);
  endfunction

  function void init();
    regm=p_sequencer.regm;
    cfg=p_sequencer.cfg;
    line=p_sequencer.line;
    vif=cfg.wb.vif;
    llave=new(1);
  endfunction

  task lock();   llave.get(1); endtask
  task unlock(); llave.put(1); endtask

  // -------------------------tiempo---------------------------------
  task wait_cycles(longint unsigned n);
    repeat (n) @(vif.mon_cb);
  endtask

  //ciclos de reloj que dura un caracter con la configuracion actual
  //se cuenta en medios bits para que quepa el 1,5 de parada
  function longint unsigned char_cycles();
    int unsigned medios;
    medios = 2 *(1 + (line.wls + 5) + line.pen);
    if (!line.stb) medios += 2;
    else if (line.wls == 0) medios += 3;
    else medios += 4;
    return 64'd8 * line.dl* medios;
  endfunction

  // ------------------------------acceso por el RAL----------------------------
  task wr(uvm_reg r, bit [7:0] v, uvm_reg_map m = null);
    maybe_illegal();
    r.write(st, v, .map(m), .parent(this));
    if (st!= UVM_IS_OK) `uvm_error("VSEQ", {"escritura fallida en ", r.get_name()})
  endtask

  task rd(uvm_reg r, output bit [7:0] v, input uvm_reg_map m = null);
    uvm_reg_data_t d;
    maybe_illegal();
    r.read(st, d, .map(m), .parent(this));
    if (st != UVM_IS_OK) `uvm_error("VSEQ", {"lectura fallida en ", r.get_name()})
    v= d[7:0];
  endtask


  //----------------acceso directo al bus-------------------------------------
  //para lo que el ral no sabe hacer como sel ilegal
  task raw_rd(bit [`UART_ADDR_WIDTH-1:0] r, output bit [7:0] v);
    wb_item it= wb_item::type_id::create("raw_rd");
    start_item(it, -1, p_sequencer.wb_sqr);
    if (!it.randomize() with { kind == WB_BUS; we == 0; adr == local::r; sel == (4'b1000 >> local::r[1:0]); delay == 0; })
      `uvm_fatal("RAND", "no se pudo aleatorizar raw_rd")
    finish_item(it);
    v=it.byte_data();
  endtask

  //lectura con sel ilegal 
  task illegal_rd();
    wb_item it= wb_item::type_id::create("ilegal");
    start_item(it, -1, p_sequencer.wb_sqr);
    if (!it.randomize() with { kind == WB_BUS; we == 0; adr inside {[0:7]}; !$onehot(sel); sel != 4'b1111; delay == 0; })
      `uvm_fatal("RAND", "no se pudo aleatorizar illegal_rd")
    finish_item(it);
  endtask

  task maybe_illegal();
    if ($urandom_range(99) < cfg.wb.sel_illegal_pct) illegal_rd();
  endtask

  // -----------------reset-----------------------------------------
  //el espejo del RAL lo pone en reset uart_ral_rst 
  task bus_reset();
    wb_item it= wb_item::type_id::create("rst");
    start_item(it, -1, p_sequencer.wb_sqr);
    if (!it.randomize() with { kind == WB_RESET; delay == 0; rst_cycles inside {[2:6]}; })
      `uvm_fatal("RAND", "no se pudo aleatorizar el reset")
    finish_item(it);
  endtask

  // ----------------------------valores de registro-----------------------
  function bit [7:0] lcr_val(bit dlab);
    return {dlab, 1'b0, 1'b0, line.eps, line.pen, line.stb, line.wls};
  endfunction

  function bit [7:0] fcr_val();
    //nivel,reservados,limpiar TX,limpiar RX,reservado
    return {line.tl, 3'b000, 1'b1, 1'b1, 1'b0};
  endfunction

  function bit [7:0] ier_val();
    //IER[0] siempre en 1, el servicio es por interrupcion
    return {4'b0000, line.ier_ms, line.ier_rls, line.ier_thre, 1'b1};
  endfunction

  function bit [7:0] mcr_val();
    //loopback OUT2 OUT1 RTS DTR
    return {3'b000, line.loop, line.mcr_bits};
  endfunction

  // --------------programar el DUT ------------------------------
  task program_dut();
    wr(regm.lcr,lcr_val(1)); // DLAB= 1
    wr(regm.dlm,line.dl[15:8], regm.map_dlab1);
    wr(regm.dll,line.dl[7:0],  regm.map_dlab1);
    wr(regm.lcr,lcr_val(0));//DLAB= 0
    wr(regm.fcr,fcr_val()); //nivel y limpiar FIFOs
    wr(regm.ier,ier_val());
    wr(regm.mcr,mcr_val());
  endtask

  // --------------------------------servicio----------------------------------
  //saca datos de la FIFO RX mientras LSR.DR=1
  task drain_rx(int unsigned n);
    bit [7:0] s,d;
    rd(regm.lsr,s);
    while (s[0] && n > 0) begin
      rd(regm.rbr,d);
      n--;
      rd(regm.lsr,s);
    end
  endtask

 //una pasada de la rutina de interrupcion, leer IIR y hacer lo que pide
  task service_once();
    bit [7:0] iir, v;
    rd(regm.iir,iir);
    if (iir[0]) return;
    case (iir[3:1])
      3'b011: rd(regm.lsr, v);
      3'b010, 3'b110: drain_rx(16);
      3'b001: ;
      3'b000: rd(regm.msr, v);
      default: `uvm_warning("VSEQ", $sformatf("IIR con un codigo que no existe: 0x%02h", iir))
    endcase
  endtask

endclass


//-------revision de registros-------------------------
//corre una vez, justo despues del reset y sin trafico

class uart_ral_check_vseq extends uart_base_vseq;
  `uvm_object_utils(uart_ral_check_vseq)

  function new(string name = "uart_ral_check_vseq");
    super.new(name);
  endfunction

  task body();
    uvm_reg_hw_reset_seq rst_seq;
    uvm_reg_bit_bash_seq bb_seq;
    uvm_reg_data_t fd, bd, orig;
    bit [7:0] v, pat[$];
    init();

    //Valores de reset
    `uvm_info("RAL", "uvm_reg_hw_reset_seq", UVM_LOW)
    rst_seq = uvm_reg_hw_reset_seq::type_id::create("rst_seq");
    rst_seq.model = regm;
    rst_seq.start(null, this);

    //LCR se saca de aqui porque el bit-bash prenderia el bit de break y stx bajaria, el monitor TX
    //podria ver un bit de inicio que no existe
    `uvm_info("RAL", "uvm_reg_bit_bash_seq", UVM_LOW)
    uvm_resource_db#(bit)::set({"REG::", regm.lcr.get_full_name()}, "NO_REG_BIT_BASH_TEST", 1);
    bb_seq = uvm_reg_bit_bash_seq::type_id::create("bb_seq");
    bb_seq.model = regm;
    bb_seq.start(null, this);

    //LCR a mano, sin break
    `uvm_info("RAL", "LCR a mano (sin break)", UVM_LOW)
    for (int b = 0; b < 8; b++) begin
      if (b == 6) continue;
      v=8'h01 << b;
      wr(regm.lcr, v);
      check_front_back(regm.lcr, v);
    end
    wr(regm.lcr, 8'h03);

    //DLL y DLM, hay que poner dlab en 1 antes de usar map_dlab1
    `uvm_info("RAL", "DLL y DLM con DLAB = 1", UVM_LOW)
    wr(regm.lcr, 8'h83);
    regm.dll.mirror(st, UVM_CHECK, .map(regm.map_dlab1), .parent(this));
    regm.dlm.mirror(st, UVM_CHECK, .map(regm.map_dlab1), .parent(this));
    pat= '{8'h55, 8'hAA, 8'hFF, $urandom_range(255)};
    foreach (pat[i]) begin
      wr(regm.dll, pat[i],  regm.map_dlab1);
      wr(regm.dlm, ~pat[i], regm.map_dlab1);
      check_front_back(regm.dll, pat[i],  regm.map_dlab1);
      check_front_back(regm.dlm, ~pat[i], regm.map_dlab1);
    end
    wr(regm.dll, 8'h00, regm.map_dlab1);
    wr(regm.dlm, 8'h00, regm.map_dlab1);
    wr(regm.lcr, 8'h03);

    //IER y SCR por puerta delantera contra trasera
    v=$urandom_range(15);
    wr(regm.ier, v);
    check_front_back(regm.ier, v);
    wr(regm.ier, 8'h00);
    v=$urandom_range(255);
    wr(regm.scr, v);
    check_front_back(regm.scr, v);

    //escribir por puerta trasera y revisar tambien por puerta trasera
    //el bus nunca ve el valor temporal, asi el scoreboard no da un error falso
    regm.scr.peek(st, orig, .parent(this));
    regm.scr.poke(st, ~orig[7:0], .parent(this));
    regm.scr.peek(st, bd, .parent(this));
    if (bd[7:0] !== ~orig[7:0])
      `uvm_error("RAL", $sformatf("SCR: poke 0x%02h, la puerta trasera ve 0x%02h", ~orig[7:0], bd[7:0]))
    regm.scr.poke(st, orig, .parent(this)); //se deja como estaba
    regm.scr.mirror(st, UVM_CHECK, .parent(this));

    //mcr se escribe, se revisa por puerta trasera y se confirma
    `uvm_info("RAL", "MCR (lectura da 0)", UVM_LOW)
    v= $urandom_range(15);
    wr(regm.mcr, v);
    regm.mcr.peek(st, bd, .parent(this));
    if (bd[4:0] !== v[4:0])
      `uvm_error("RAL", $sformatf("MCR: se escribió 0x%02h, la puerta trasera ve 0x%02h", v, bd[4:0]))
    raw_rd(4, v);
    if (v !== 8'h00)
      `uvm_error("RAL", $sformatf("leer MCR debería dar 0 (AMB-02) y dio 0x%02h", v))
    wr(regm.mcr, 8'h00);

    //debug1 y debug2 (32 bits, sel de 1111), en reposo no cambian, asi que el bus y la puerta trasera tienen que dar lo mismo
    `uvm_info("RAL", "DEBUG1 y DEBUG2", UVM_LOW)
    check_debug(regm.debug1);
    check_debug(regm.debug2);
  endtask

  //lee r por el bus y por puerta trasera y compara las dos con lo esperado
  task check_front_back(uvm_reg r, bit [7:0] esperado, uvm_reg_map m = null);
    uvm_reg_data_t fd, bd;
    r.read(st, fd, .map(m), .parent(this));
    r.peek(st, bd, .parent(this));
    if (st != UVM_IS_OK) `uvm_error("RAL", {"peek falló en ", r.get_name()})
    if (fd[7:0] !== esperado || bd[7:0] !== esperado)
      `uvm_error("RAL", $sformatf("%s: esperado 0x%02h, bus 0x%02h, puerta trasera 0x%02h",
                                  r.get_name(), esperado, fd[7:0], bd[7:0]))
  endtask

  task check_debug(uvm_reg r);
    uvm_reg_data_t fd, bd;
    r.read(st, fd, .map(regm.map_dbg), .parent(this));
    r.peek(st, bd, .parent(this));
    if (fd[31:0] !== bd[31:0])
      `uvm_error("RAL", $sformatf("%s: bus 0x%08h, puerta trasera 0x%08h",
                                  r.get_name(), fd[31:0], bd[31:0]))
  endtask

endclass


// ----------------------------secuencia principal----------------------------

class uart_main_vseq extends uart_base_vseq;
  `uvm_object_utils(uart_main_vseq)

  //lo que se decide en cada episodio
  uart_dir_e dir;
  int unsigned nchars;
  bit do_reset;
  bit stop_svc; //le dice al hilo de servicio que ya termino
  bit [3:0] pines;

  function new(string name = "uart_main_vseq");
    super.new(name);
  endfunction

  task body();
    uart_ral_check_vseq rc;
    init();
    pines= 4'b0000;
    wait_cycles(10);// el driver WB da el reset inicial

    rc= uart_ral_check_vseq::type_id::create("rc");
    rc.start(p_sequencer, this);

    for (int i = 0; i < cfg.episodes; i++) run_episode(i);
    wait_cycles(100);
  endtask

  //------------------------------------------------------------- episodio ---
  task run_episode(int idx);
    pick_episode(idx);

    lock();
    program_dut();
    unlock();

    //El servicio corre aparte porque tiene que seguir atendiendo mientras se cierra el episodio
    stop_svc = 0;
    fork
      svc_thread();
    join_none

    fork
      tx_thread();
      rx_thread();
      mdm_thread();
      rst_thread();
    join

    close_episode();
    stop_svc= 1;
    wait fork; //espera que svc_thread salga

    uvm_event_pool::get_global("uart_episode_done").trigger();
  endtask

  //aleatoriza linea y decide direccion, cantidad de caracteres y reset
  task pick_episode(int idx);
    if (!line.randomize()) `uvm_fatal("RAND", "no se pudo aleatorizar uart_line_cfg")

    randcase
      cfg.dir_w[0]: dir = DIR_TX;
      cfg.dir_w[1]: dir = DIR_RX;
      cfg.dir_w[2]: dir = DIR_BOTH;
    endcase
    if (line.loop) dir = DIR_TX;//en loopback no entra nada por srx

    nchars = $urandom_range(cfg.nchars_max, cfg.nchars_min);
    if (line.dl >= 256 && nchars > cfg.slow_chars_max)
      nchars=cfg.slow_chars_max; //DL grande si no, no termina nunca
    do_reset=($urandom_range(99) < cfg.rst_pct);
    //el scoreboard y la cobertura leen esto de linea
    line.dir    = dir;
    line.nchars = nchars;
    `uvm_info("VSEQ", $sformatf("Episodio %0d: %s | dir=%s nchars=%0d reset=%0b",
                                idx, line.convert2string(), dir.name(), nchars, do_reset), UVM_LOW)
  endtask

  // ---------------------tx------------------------------------------------
  task tx_thread();
    if (dir == DIR_RX) return;
    repeat (nchars) begin
      lock();
      wr(regm.thr, $urandom_range(255));
      unlock();
    end
  endtask

  //--------------------------rx-------------------------------------------
  //El agente serie manda caracteres con el mismo formato que el dut
  task rx_thread();
    bit ruido;
    if (line.loop) begin
      ruido=($urandom_range(99) < cfg.ser.loop_noise_pct);
      if (!ruido) return;
    end else if (dir == DIR_TX) begin
      return;
    end

    repeat (nchars) begin
      ser_item it = ser_item::type_id::create("rx");
      start_item(it, -1, p_sequencer.ser_sqr);
      if (line.loop) begin
        // ruido: cualquier formato
        if (!it.randomize() with { dir == SER_RX; gap <= local::cfg.ser.gap_max; })
          `uvm_fatal("RAND", "no se pudo aleatorizar el ruido serie")
      end else begin
        if (!it.randomize() with { dir == SER_RX;
                                   wls == local::line.wls; pen == local::line.pen;
                                   eps == local::line.eps; stb == local::line.stb;
                                   gap <= local::cfg.ser.gap_max; })
          `uvm_fatal("RAND", "no se pudo aleatorizar el carácter RX")
      end
      finish_item(it);
    end
  endtask

  // -------------------modem--------------------------------------------
  task mdm_thread();
    int unsigned     npulsos;
    longint unsigned espacio;
    if ($urandom_range(99) >= cfg.mdm.toggle_pct) return;

    npulsos= $urandom_range(4, 1);
    espacio= (nchars * char_cycles()) / (2 * npulsos) + 1;   //repartidos en el episodio
    repeat (npulsos) begin
      int unsigned pin = $urandom_range(3);
      wait_cycles($urandom_range(espacio));
      set_pin(pin);
      wait_cycles($urandom_range(espacio));
      set_pin(pin);
    end
  endtask

  task set_pin(int unsigned pin);
    modem_item it = modem_item::type_id::create("mdm");
    pines[pin] = ~pines[pin];
    start_item(it, -1, p_sequencer.mdm_sqr);
    if (!it.randomize() with { kind == MDM_DRIVE;
                               cts == local::pines[0]; dsr == local::pines[1];
                               ri  == local::pines[2]; dcd == local::pines[3]; })
      `uvm_fatal("RAND", "no se pudo aleatorizar modem_item")
    finish_item(it);
  endtask

  // -----------------------------reset------------------------------
  //En un momento al azar dentro de lo que deberia durar el episodio
  task rst_thread();
    if (!do_reset) return;
    wait_cycles($urandom_range(nchars * char_cycles()));
    lock();
    `uvm_info("VSEQ", "reset en medio del episodio", UVM_LOW)
    bus_reset();
    program_dut();
    unlock();
  endtask

  //--------------------------------servicio---------------------------------
  task svc_thread();
    forever begin
      while (vif.mon_cb.irq !== 1'b1 && !stop_svc) @(vif.mon_cb);
      if (stop_svc) break;
      wait_cycles($urandom_range(cfg.svc_delay_max, cfg.svc_delay_min) * char_cycles());
      lock();
      service_once();
      unlock();
    end
  endtask

  //----------------------cierre----------------------------------
  //esperar que salga lo ultimo por TX y que llegue lo último por RX,
  // vaciar la FIFO RX y revisar el espejo de los registros que se leen
  task close_episode();
    bit [7:0] s;
    longint unsigned t0, lim;

    t0= vif.mon_cb.cnt;
    lim= 20* char_cycles() + 1000;
    forever begin
      lock(); rd(regm.lsr, s); unlock();
      if (s[6]) break;
      if (vif.mon_cb.cnt - t0 > lim) begin
        `uvm_error("VSEQ", $sformatf("TEMT nunca llegó a 1 (LSR=0x%02h)", s))
        break;
      end
      wait_cycles(char_cycles());
    end

    // RX, el ultimo caracter ya lo termino de mandar el agente
    wait_cycles(char_cycles()+10);
    lock();
    drain_rx(32);
    rd(regm.iir, s);// limpia THRE si quedo pendiente
    regm.lcr.mirror(st, UVM_CHECK, .parent(this));
    regm.ier.mirror(st, UVM_CHECK, .parent(this));
    regm.scr.mirror(st, UVM_CHECK, .parent(this));
    unlock();
  endtask

endclass