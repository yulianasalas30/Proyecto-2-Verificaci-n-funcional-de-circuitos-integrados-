//-------------------
// uart_scoreboard.svh
// Scoreboard y modelo de referencia para el UART
//
//Este modelo avanza ciclo a ciclo (o marcas de DL ) , tiene un retraso para que monitores
//puedan capturar los datos y enviarlos al scoreboard, viene de uart_scb_cfg, los monitorees tienen 
//un identificador para ver lo que ocurrio y scoreboard ordena
//
//Lo que compara es lo siguiente:
// -Cada lectura de los registros por el bus contra RBR, IER, IIR, LCR, LSR, MSR,
// scratch y la lectura de MCR, ademas el DLAB=1, con 0 da DLL y con 1 da DLM
// -Caracter que sale por stx, contra lo que saca TX
// -Los bytes de RBR con el primero de RX, o escrituras a THR en loopback
// -el int_o comparado con cambios y tolerancia de 2 ciclos
// -RTS y DTR contra el ultimo de  MCR
// -Errores conocidos y un knob de uart_scb_cfg para ver si es error o aviso
//
//Memorias con colas de 16, una sobrescribe el mas antiguo, esto desde RTL
//------------------------- ver en que posicion queda, tiene que tener un modelo, revisar historia de cola

//funciona en nivel mas alto

//XX simulacion no sabe que es

// Tolerancias: las máquinas del DUT solo avanzan en las marcas, así que los
// eventos del DUT ocurren entre 0 y DL + unos ciclos después del instante
// nominal del modelo. En esa ventana no se comparan los bits afectados y se
// cuenta como "omitido por ambigüedad".
// ------------------------------

typedef enum {EV_WB, EV_CFG, EV_FIFO, EV_IIR, EV_MDM, EV_RST, EV_EPI} uart_evt_e;

// Evento que el modelo publica para la cobertura funcional (uart_cov.svh).
class uart_evt extends uvm_object;
  `uvm_object_utils(uart_evt)
  uart_evt_e       kind;
  // acceso al bus
  bit [4:0]        adr;
  bit              we, sel_ill;
  // configuración vigente
  bit [1:0]        wls;
  bit              stb, pen, eps, loop;
  bit [15:0]       dl;
  bit [1:0]        tl_sel;
  bit [3:0]        ier;
  // FIFO
  bit              is_tx;
  int unsigned     level;          // nivel antes de la operación
  // IIR
  bit [3:0]        iid;            // código leído del DUT
  int unsigned     npend;          // fuentes pendientes según el modelo
  longint unsigned delay;          // ciclos desde que subió int_o
  // módem
  int unsigned     sig;            // 0 cts, 1 dsr, 2 ri, 3 dcd
  bit              rising;
  // reset
  bit              busy;           // el reset cayó con tráfico
  // episodio
  uart_dir_e       dir;
  int unsigned     nchars;
  function new(string name = "uart_evt"); super.new(name); endfunction
endclass

// Dato dentro de una FIFO del modelo.
class uart_ent;
  bit [7:0] val;
  bit       alt_v;                 // hay un valor alternativo (AMB-12)
  bit [7:0] alt;
  function new(bit [7:0] v);
    val = v; alt_v = 0; alt = 0;
  endfunction
endclass

// Carácter que el modelo espera ver salir por stx.
class uart_txexp;
  bit [7:0]        val;
  bit              alt_v;
  bit [7:0]        alt;
  longint unsigned start_pred;     // bajada prevista del bit de inicio
  longint unsigned end_pred;       // fin previsto de la trama
  bit [4:0]        lcr_snap;       // formato con que se sacó de la FIFO
  bit [15:0]       dl_snap;
endclass

typedef uart_ent   ent_q_t[$];
typedef modem_item mdm_q_t[$];

// -----------------------------------------------------------------------------
class uart_scoreboard extends uvm_component;
  `uvm_component_utils(uart_scoreboard)

  // Los conecta uart_env: wb_agt.mon.ap -> wb_fifo, wb_agt.mon.evt_ap -> evt_fifo,
  // ser_agt.ap_tx -> ser_tx_fifo, ser_agt.ap_rx -> ser_rx_fifo,
  // mdm_agt.ap -> mdm_fifo, cov_ap -> cov.
  uvm_tlm_analysis_fifo #(wb_item)      wb_fifo;      // accesos al bus (WB_BUS)
  uvm_tlm_analysis_fifo #(wb_item)      evt_fifo;     // reset (WB_RESET) e int_o (WB_IRQ)
  uvm_tlm_analysis_fifo #(ser_item)     ser_tx_fifo;  // caracteres vistos en stx
  uvm_tlm_analysis_fifo #(ser_item)     ser_rx_fifo;  // caracteres vistos en srx
  uvm_tlm_analysis_fifo #(modem_item)   mdm_fifo;     // pines de módem
  uvm_analysis_port #(uart_evt)         cov_ap;

  uart_env_cfg   cfg;
  virtual wb_if  vif;

  // ---------------------------------------------------------------- contratos
  // De wb_item (wb_agent.sv) se usa: kind, we, sel, data, stamp, reg_addr(),
  // byte_data() y sel_legal(). El reset llega como WB_RESET con data[0] = 1 y
  // el int_o como WB_IRQ con data[0] = valor, ambos por evt_ap.
  // El fin de episodio llega por el evento global "uart_episode_done" que
  // dispara uart_main_vseq. El sentido y la cantidad de caracteres se cuentan
  // aquí, así no dependen de que la secuencia cambie line antes de tiempo.
  //
  // De ser_item (ser_agent.svh) se usa: data[7:0] (con ceros en los bits que
  // sobran de un carácter corto), parity_err, frame_err, start_edge (primer
  // ciclo con el bit de inicio en 0) y end_edge (mitad del primer bit de
  // parada). Un break llega como frame_err con data = 0. Los monitores
  // decodifican con el formato de cfg.ser: la secuencia debe llamar a
  // cfg.ser.set_format() al programar el DUT (on_tx_item lo comprueba).
  // De modem_item (modem_agent.svh) se usa: cts, dsr, ri, dcd, rts, dtr y stamp.
  // El monitor publica un item cada vez que cambia cualquiera de sus siete
  // campos, int_o incluido; aquí solo se actúa sobre los cambios de pines.
  // De uart_scb_cfg (uart_cfg.svh) solo se usa waive_bugs: vale para los cuatro
  // errores conocidos (AMB-03, 04, 05 y 12).

  // ------------------------------------------------ parámetros de calibración
  // Se ajustan en la primera simulación; no son plusargs (uart_scb_cfg solo
  // trae waive_bugs).
  int unsigned lag            = 8;    // ciclos de retraso fijo del modelo
  int unsigned lag_marks      = 40;   // marcas (16 x DL) de retraso, para que los monitores alcancen a publicar
  int unsigned tol_marks      = 3;    // tolerancia del inicio de trama en stx, en marcas
  int unsigned tx_start_marks = 1;    // marcas entre sacar el dato de la FIFO y el bit de inicio
  int unsigned rx_lat         = 4;    // ciclos entre el centro del bit de parada y el empuje a la RX FIFO
  int unsigned int_tol        = 4;    // ciclos de ambigüedad al comparar int_o
  bit          int_check_en   = 1;    // comparar int_o contra el modelo
  bit          check_fmt      = 1;    // comparar el formato de los monitores con el LCR y DL del modelo

  // -------------------------------------------------- estado previsto del DUT
  bit [7:0]   lcr = 8'h03;
  bit [3:0]   ier;
  bit [4:0]   mcr, mcr_prev;
  bit [7:0]   scr;
  bit [1:0]   fcr_tl = 2'b11;
  bit [15:0]  dl;
  bit         in_reset = 1;

  ent_q_t     txq, rxq;                         // FIFOs (16 entradas)
  uart_txexp  tx_exp[$];                        // lo que se espera ver en stx
  uart_txexp  tx_cur;                           // carácter en el transmisor
  bit         tx_busy;
  bit         thre = 1, temt = 1, oe;
  int unsigned tx_unc;                          // empujes dudosos con la TX FIFO llena

  longint unsigned thre_deadline, tx_idle_at, tx_pop_at, thr_wr_at;
  longint unsigned rx_push_at, toc_deadline;
  longint unsigned mdm_amb_until, int_amb_until, mcr_wr_at;

  // Interrupciones: pendientes y su versión retrasada (detección de subida)
  bit rls_pnd, rda_pnd, thre_pnd, ms_pnd, ti_pnd;
  bit rls_d, rda_d, thre_d, ms_d, ti_d;
  bit f_clr_rls, f_clr_rda, f_clr_thre, f_clr_ms, f_clr_ti;
  bit int_exp, int_exp_prev, int_obs, int_obs_valid, int_mis;
  longint unsigned int_rise_at;

  // Módem. pins[i]: 0 cts, 1 dsr, 2 ri, 3 dcd (valor del pin).
  bit [3:0] pins, delta_rtl;
  bit       pin_seen[4];
  bit       teri_spec;
  // Decisión AMB-05: la especificación dice "RI pasa de 0 a 1". Se interpreta
  // sobre el bit RI de MSR (complemento del pin), o sea, el pin baja.
  // PEND P-44 (grupo): confirmar a cuál flanco se refiere.
  localparam bit TERI_ON_PIN_RISE = 1'b0;

  // Entradas indexadas por estampa
  wb_item         bus_at[longint unsigned];
  bit             rst_at[longint unsigned];
  ser_item        tx_at[longint unsigned];
  ser_item        rx_at[longint unsigned];
  mdm_q_t         mdm_at[longint unsigned];
  bit             irq_at[longint unsigned];
  bit             ep_at[longint unsigned];      // fin de episodio
  int unsigned    ep_tx, ep_rx;                 // caracteres del episodio en curso
  ent_q_t         rx_sched[longint unsigned];   // cargas futuras de la RX FIFO

  longint unsigned next_c = 0, last_now = 0;

  // Estadísticas
  int unsigned n_reads, n_tx, n_rx, n_irq_checks, n_errors, n_amb, n_noise;
  int unsigned n_rbr_empty, n_overrun, n_tx_full, n_stage2, n_cut;
  longint unsigned rst_assert_at;               // ciclo en que subió el último reset
  int unsigned n_known[string];

  function new(string name, uvm_component parent);
    super.new(name, parent);
    wb_fifo  = new("wb_fifo",  this);
    evt_fifo = new("evt_fifo", this);
    ser_tx_fifo = new("ser_tx_fifo", this);
    ser_rx_fifo = new("ser_rx_fifo", this);
    mdm_fifo = new("mdm_fifo", this);
    cov_ap   = new("cov_ap",   this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(uart_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "uart_scoreboard sin uart_env_cfg")
    vif = cfg.wb.vif;
  endfunction

  // ------------------------------------------------------------ recolección
  task run_phase(uvm_phase phase);
    fork
      collect_wb();
      collect_evt();
      collect_ser_tx();
      collect_ser_rx();
      collect_mdm();
      collect_ep();
    join_none
    forever begin
      @(vif.mon_cb);
      last_now = vif.mon_cb.cnt;
      while (next_c + eff_lag() <= last_now) begin
        step(next_c);
        next_c++;
      end
    end
  endtask

  task collect_wb();
    wb_item t;
    forever begin
      wb_fifo.get(t);
      bus_at[t.stamp] = t;
    end
  endtask

  task collect_evt();
    wb_item t;
    forever begin
      evt_fifo.get(t);
      if (t.kind == WB_RESET)    rst_at[t.stamp] = t.data[0];
      else if (t.kind == WB_IRQ) irq_at[t.stamp] = t.data[0];
    end
  endtask

  // El agente serie publica los caracteres de stx y de srx por puertos distintos.
  task collect_ser_tx();
    ser_item x;
    forever begin
      ser_tx_fifo.get(x);
      if (tx_at.exists(x.end_edge))
        err("SCB_TX", $sformatf("dos caracteres de stx terminan en el mismo ciclo %0d", x.end_edge));
      tx_at[x.end_edge] = x;
    end
  endtask

  task collect_ser_rx();
    ser_item x;
    forever begin
      ser_rx_fifo.get(x);
      if (rx_at.exists(x.end_edge))
        err("SCB_RX", $sformatf("dos caracteres de srx terminan en el mismo ciclo %0d", x.end_edge));
      rx_at[x.end_edge] = x;
    end
  endtask

  task collect_mdm();
    modem_item m;
    forever begin
      mdm_fifo.get(m);
      if (!mdm_at.exists(m.stamp)) mdm_at[m.stamp] = {};
      mdm_at[m.stamp].push_back(m);
    end
  endtask

  // La secuencia principal dispara este evento al cerrar cada episodio.
  task collect_ep();
    uvm_event ev = uvm_event_pool::get_global("uart_episode_done");
    forever begin
      ev.wait_trigger();
      ep_at[vif.mon_cb.cnt] = 1'b1;
    end
  endtask

  // ------------------------------------------------------------- utilidades
  function void err(string id, string msg);
    n_errors++;
    `uvm_error(id, msg)
  endfunction

  function bit waived(string id);
    case (id)
      "KNOWN_BUG_AMB03",
      "KNOWN_BUG_AMB04",
      "KNOWN_BUG_AMB05",
      "KNOWN_BUG_AMB12": return cfg.scb.waive_bugs;
      default:           return 0;
    endcase
  endfunction

  // Error conocido: aviso (una sola vez por ID) si el knob lo permite,
  // error en cada ocurrencia si no.
  function void known(string id, string msg);
    n_known[id]++;
    if (waived(id)) begin
      if (n_known[id] == 1) begin
        string full = {msg, " (error conocido; se reporta una sola vez)"};
        `uvm_warning(id, full)
      end
    end else begin
      err(id, msg);
    end
  endfunction

  function longint unsigned dl_eff();
    return (dl == 0) ? 1 : dl;
  endfunction

  function longint unsigned eff_lag();
    return lag + lag_marks * dl_eff();
  endfunction

  // Holgura de una ventana de ambigüedad: una marca más unos ciclos de lógica.
  function longint unsigned slack();
    return dl_eff() + 8;
  endfunction

  function bit near(longint unsigned c, longint unsigned t0);
    return (c + 3 >= t0) && (c <= t0 + slack());
  endfunction

  function bit tx_amb(longint unsigned c);
    return near(c, tx_pop_at) || near(c, tx_idle_at) || near(c, thre_deadline) || near(c, thr_wr_at);
  endfunction

  function bit rx_amb(longint unsigned c);
    return near(c, rx_push_at);
  endfunction

  function bit ti_amb(longint unsigned c);
    return (rxq.size() > 0) && (c + 3 >= toc_deadline) && (c <= toc_deadline + slack());
  endfunction

  function bit irq_ambiguous(longint unsigned c);
    return tx_amb(c) || rx_amb(c) || ti_amb(c) || (c <= int_amb_until);
  endfunction

  // Largo del carácter en medios bits: inicio + datos + paridad + parada
  function int unsigned bits_x2();
    int unsigned wl  = 5 + lcr[1:0];
    int unsigned stp = lcr[2] ? ((wl == 5) ? 3 : 4) : 2;
    return 2 * (1 + wl + lcr[3]) + stp;
  endfunction

  function longint unsigned frame_cyc();      // trama completa
    return bits_x2() * 8 * dl_eff();
  endfunction

  function longint unsigned toc_cyc();        // timeout: 4 tiempos de carácter
    return 32 * bits_x2() * dl_eff();
  endfunction

  function longint unsigned thre_delay_cyc(); // THRE se retrasa un carácter menos el bit de parada (AMB-10)
    return 8 * (bits_x2() - 2) * dl_eff();
  endfunction

  function longint unsigned pre_stop_cyc();   // desde el bit de inicio hasta la mitad de la parada
    return (((1 + 5 + lcr[1:0] + lcr[3]) * 16) + 8) * dl_eff();
  endfunction

  function longint unsigned rest_cyc(bit [4:0] l, bit [15:0] d);  // de la mitad de la parada al fin de la trama
    int unsigned wl  = 5 + l[1:0];
    int unsigned stp = l[2] ? ((wl == 5) ? 3 : 4) : 2;
    return (stp - 1) * 8 * ((d == 0) ? 1 : d);
  endfunction

  function bit [7:0] wl_mask();
    case (lcr[1:0])
      2'd0:    return 8'h1F;
      2'd1:    return 8'h3F;
      2'd2:    return 8'h7F;
      default: return 8'hFF;
    endcase
  endfunction

  function int unsigned tl_val();
    case (fcr_tl)
      2'd0:    return 1;
      2'd1:    return 4;
      2'd2:    return 8;
      default: return 14;
    endcase
  endfunction

  function uart_evt new_evt(uart_evt_e k);
    uart_evt e = new("e");
    e.kind   = k;
    e.wls    = lcr[1:0];
    e.stb    = lcr[2];
    e.pen    = lcr[3];
    e.eps    = lcr[4];
    e.loop   = mcr[4];
    e.dl     = dl;
    e.tl_sel = fcr_tl;
    e.ier    = ier;
    return e;
  endfunction

  function void apply_reset(longint unsigned c);
    lcr = 8'h03; ier = 0; mcr = 0; mcr_prev = 0; mcr_wr_at = c;
    scr = 0; fcr_tl = 2'b11; dl = 0;
    txq.delete(); rxq.delete(); tx_exp.delete(); rx_sched.delete();
    tx_cur = null; tx_busy = 0; tx_unc = 0;
    thre = 1; temt = 1; oe = 0;
    thre_deadline = 0; tx_idle_at = 0; tx_pop_at = 0; thr_wr_at = 0; rx_push_at = 0;
    toc_deadline = c + toc_cyc();
    rls_pnd = 0; rda_pnd = 0; thre_pnd = 0; ms_pnd = 0; ti_pnd = 0;
    rls_d = 0; rda_d = 0; thre_d = 0; ms_d = 0; ti_d = 0;
    delta_rtl = 0; teri_spec = 0;
    int_exp = 0; int_exp_prev = 0; int_mis = 0;
    int_amb_until = c + int_tol + slack();
    mdm_amb_until = c + 4;
  endfunction

  // ------------------------------------------------------------ valores previstos
  function bit [7:0] lsr_byte();
    return {oe, temt, thre, 3'b000, oe, (rxq.size() > 0)};
  endfunction

  // Código de IIR de 4 bits y número de fuentes pendientes
  function bit [3:0] iir_code(output int unsigned npend);
    bit rda_lvl = ier[0] && (rxq.size() >= tl_val());
    npend = rls_pnd + rda_lvl + ti_pnd + thre_pnd + ms_pnd;
    if (rls_pnd)       return 4'b0110;
    else if (rda_lvl)  return 4'b0100;
    else if (ti_pnd)   return 4'b1100;
    else if (thre_pnd) return 4'b0010;
    else if (ms_pnd)   return 4'b0000;
    else               return 4'b0001;
  endfunction

  function bit [3:0] msr_hi_rtl();
    return mcr[4] ? {mcr[3], mcr[2], mcr[0], mcr[1]} : pins;
  endfunction

  function bit [3:0] msr_hi_spec();
    return mcr[4] ? {mcr[3], mcr[2], mcr[0], mcr[1]} : ~pins;
  endfunction

  // ------------------------------------------------------- comparaciones
  // Compara el byte leído. Con sel que no sea de un solo bit el DUT devuelve 0
  // en toda la palabra (AMB-06), aunque el registro sí hace su efecto.
  function void cmp_read(wb_item t, bit [7:0] exp, bit [7:0] msk, string nm);
    bit [7:0] got = t.byte_data();
    n_reads++;
    if (!$onehot(t.sel)) begin
      if (t.data !== 32'h0)
        err("SCB_READ", $sformatf("lectura de %s con sel=%b en el ciclo %0d: DUT 0x%08h, modelo 0x00000000",
                                  nm, t.sel, t.stamp, t.data));
    end else if (((got ^ exp) & msk) !== 8'h00) begin
      err("SCB_READ", $sformatf("lectura de %s en el ciclo %0d: DUT 0x%02h, modelo 0x%02h (máscara 0x%02h)",
                                nm, t.stamp, got, exp, msk));
    end
  endfunction

  function void check_debug(longint unsigned c, wb_item t);
    bit [31:0]   exp, msk;
    int unsigned n;
    bit [3:0]    code;
    bit [7:0]    msr_rtl;
    msk     = 32'hFFFF_FFFF;
    code    = iir_code(n);
    msr_rtl = {msr_hi_rtl(), delta_rtl};
    if (t.reg_addr() == 5'd8) begin
      // Debug 1: LSR[7:0], IER[11:8], IIR[15:12], LCR[23:16], MSR[31:24]
      exp = {msr_rtl, lcr, code, ier, lsr_byte()};
      if (rx_amb(c))     msk[1:0] = 2'b00;
      if (rx_amb(c))     msk[7]   = 1'b0;
      if (tx_amb(c))     msk[6:5] = 2'b00;
      if (irq_ambiguous(c)) msk[15:12] = 4'h0;
      if (c <= mdm_amb_until) msk[31:24] = 8'h00;
    end else begin
      // Debug 2: TSTATE[2:0], TF_COUNT[7:3], RSTATE[11:8], RF_COUNT[16:12],
      //          MCR[21:17], FCR[23:22]
      exp = 32'h0;
      exp[7:3]   = txq.size();
      exp[16:12] = rxq.size();
      exp[21:17] = mcr;
      exp[23:22] = fcr_tl;
      msk = 32'h00FF_FFFF;
      msk[2:0]   = 3'b000;       // estado del transmisor: no se modela
      msk[11:8]  = 4'h0;         // estado del receptor: no se modela
      if (tx_amb(c)) msk[7:3]   = 5'h0;
      if (rx_amb(c)) msk[16:12] = 5'h0;
    end
    n_reads++;
    if (((t.data ^ exp) & msk) !== 32'h0)
      err("SCB_DEBUG", $sformatf("lectura de Debug%0d en el ciclo %0d: DUT 0x%08h, modelo 0x%08h (máscara 0x%08h)",
                                 (t.reg_addr() == 5'd8) ? 1 : 2, c, t.data, exp, msk));
  endfunction

  // -------------------------------------------------------------- bus
  function void do_bus(longint unsigned c, wb_item t);
    uart_evt e = new_evt(EV_WB);
    e.adr     = t.reg_addr();
    e.we      = t.we;
    e.sel_ill = !t.sel_legal();
    cov_ap.write(e);
    if (t.we) do_write(c, t);
    else      do_read(c, t);
  endfunction

  function void do_write(longint unsigned c, wb_item t);
    bit       dlab = lcr[7];
    bit [7:0] d    = t.byte_data();   // con sel ilegal el RTL toma el carril [7:0]
    case (t.reg_addr())
      5'd0: begin
        if (dlab) dl[7:0] = d;
        else      thr_write(c, d);
      end
      5'd1: begin
        if (dlab) dl[15:8] = d;
        else      ier = d[3:0];
      end
      5'd2: begin
        fcr_tl = d[7:6];
        if (d[1]) begin rxq.delete(); oe = 0; end   // limpia la RX FIFO y el overrun
        if (d[2]) txq.delete();                     // limpia la TX FIFO
      end
      5'd3: lcr = d;
      5'd4: begin
        mcr_prev  = mcr;
        mcr       = d[4:0];
        mcr_wr_at = c;
        // Fin de la programación del episodio: se muestrea cg_cfg
        cov_ap.write(new_evt(EV_CFG));
      end
      5'd7: scr = d;
      default: ;
    endcase
  endfunction

  function void thr_write(longint unsigned c, bit [7:0] d);
    uart_ent e   = new(d);
    uart_evt ev  = new_evt(EV_FIFO);
    ev.is_tx  = 1;
    ev.level  = txq.size();
    cov_ap.write(ev);
    f_clr_thre = 1;
    ep_tx++;
    if (thre) thre_deadline = c + thre_delay_cyc();   // AMB-10
    thre = 0; temt = 0;
    thr_wr_at = c;
    if (txq.size() < 16) begin
      txq.push_back(e);
    end else if (near(c, tx_pop_at)) begin
      // Justo se está sacando un dato: no se sabe si el DUT lo aceptó.
      tx_unc++;
      n_amb++;
    end else begin
      // FIFO llena: por especificación el dato nuevo se pierde. El RTL
      // sobrescribe al más antiguo (AMB-12), se guarda como alternativo.
      n_tx_full++;
      txq[0].alt_v = 1;
      txq[0].alt   = d;
    end
  endfunction

  function void do_read(longint unsigned c, wb_item t);
    bit dlab  = lcr[7];
    bit legal = $onehot(t.sel);
    // Debug 1 y 2: solo con sel = 1111
    if (t.sel == 4'b1111 && (t.reg_addr() == 5'd8 || t.reg_addr() == 5'd12)) begin
      check_debug(c, t);
      return;
    end
    case (t.reg_addr())
      5'd0: begin
        if (dlab) cmp_read(t, dl[7:0], 8'hFF, "DLL");
        else      rbr_read(c, t, legal);
      end
      5'd1: begin
        if (dlab) cmp_read(t, dl[15:8], 8'hFF, "DLM");
        else      cmp_read(t, {4'h0, ier}, 8'hFF, "IER");
      end
      5'd2: iir_read(c, t, legal);
      5'd3: cmp_read(t, lcr, 8'hFF, "LCR");
      5'd4: cmp_read(t, 8'h00, 8'hFF, "MCR");            // AMB-02: leer la dirección 4 da 0
      5'd5: lsr_read(c, t, legal);
      5'd6: msr_read(c, t, legal);
      5'd7: cmp_read(t, scr, 8'hFF, "SCR");              // AMB-01: scratch existe
      default: cmp_read(t, 8'h00, 8'hFF, "otra dirección");
    endcase
  endfunction

  function void rbr_read(longint unsigned c, wb_item t, bit legal);
    uart_ent     e;
    int unsigned lvl = rxq.size();
    bit [7:0]    msk = wl_mask();
    if (lvl == 0) begin
      // D-06: leer RBR con la FIFO vacía no se compara (X o dato viejo, AMB-13).
      n_rbr_empty++;
      `uvm_warning("RBR_EMPTY", $sformatf("lectura de RBR con la RX FIFO vacía en el ciclo %0d (no se compara)", c))
    end else begin
      e = rxq.pop_front();
      if (!legal) begin
        cmp_read(t, 8'h00, 8'hFF, "RBR");     // el dato sale de la FIFO pero el DUT devuelve 0
      end else if (rx_amb(c) && lvl <= 1) begin
        n_amb++;
      end else begin
        n_reads++;
        if (t.byte_data() !== e.val) begin
          if (e.alt_v && t.byte_data() === (e.alt & msk))
            known("KNOWN_BUG_AMB12", $sformatf("RBR en el ciclo %0d: el DUT devolvió 0x%02h (dato nuevo que sobrescribió al más antiguo), la especificación dice 0x%02h",
                                               c, t.byte_data(), e.val));
          else
            err("SCB_RBR", $sformatf("RBR en el ciclo %0d: DUT 0x%02h, modelo 0x%02h", c, t.byte_data(), e.val));
        end
      end
      n_rx++;
      f_clr_ti = 1;
      if (lvl == tl_val()) f_clr_rda = 1;
      toc_deadline = c + toc_cyc();
    end
  endfunction

  function void iir_read(longint unsigned c, wb_item t, bit legal);
    int unsigned n;
    bit [3:0]    code;
    bit [7:0]    exp;
    uart_evt     e;
    code = iir_code(n);
    exp  = {4'b1100, code};
    if (legal) begin
      e = new_evt(EV_IIR);
      e.iid   = t.byte_data() & 8'h0F;
      e.npend = n;
      e.delay = (c >= int_rise_at) ? (c - int_rise_at) : 0;
      cov_ap.write(e);
    end
    if (legal && irq_ambiguous(c)) n_amb++;
    else                           cmp_read(t, exp, 8'hFF, "IIR");
    // AMB-09: con DLAB = 1 la lectura no tiene efectos
    if (!lcr[7] && code == 4'b0010) f_clr_thre = 1;
  endfunction

  function void lsr_read(longint unsigned c, wb_item t, bit legal);
    bit [7:0] exp = lsr_byte();
    bit [7:0] msk = 8'hFF;
    if (rx_amb(c)) msk = msk & 8'h7C;          // DR, OE y EI pueden estar cambiando
    if (tx_amb(c)) msk = msk & 8'h9F;          // THRE y TEMT pueden estar cambiando
    if (msk != 8'hFF) n_amb++;
    cmp_read(t, exp, msk, "LSR");
    if (!lcr[7]) begin                         // AMB-09
      f_clr_rls = 1;
      oe        = 0;
    end
  endfunction

  function void msr_read(longint unsigned c, wb_item t, bit legal);
    bit [3:0] hi_rtl  = msr_hi_rtl();
    bit [3:0] hi_spec = msr_hi_spec();
    bit [7:0] e_rtl   = {hi_rtl, delta_rtl};
    bit [7:0] e_spec  = {hi_spec, delta_rtl[3], teri_spec, delta_rtl[1:0]};
    bit [7:0] got     = t.byte_data();
    if (!legal) begin
      cmp_read(t, e_spec, 8'hFF, "MSR");
    end else if (c <= mdm_amb_until) begin
      n_amb++;
    end else begin
      n_reads++;
      if (got !== e_spec) begin
        if (got === e_rtl) begin
          if (hi_rtl !== hi_spec)
            known("KNOWN_BUG_AMB04", $sformatf("MSR[7:4] en el ciclo %0d: el DUT da 0x%01h (pines sin complementar), la especificación dice 0x%01h",
                                               c, got[7:4], hi_spec));
          if (e_rtl[2] !== e_spec[2])
            known("KNOWN_BUG_AMB05", $sformatf("MSR[2] (TERI) en el ciclo %0d: el DUT da %0b, la especificación dice %0b",
                                               c, e_rtl[2], e_spec[2]));
        end else begin
          err("SCB_MSR", $sformatf("MSR en el ciclo %0d: DUT 0x%02h, modelo 0x%02h (RTL 0x%02h)",
                                   c, got, e_spec, e_rtl));
        end
      end
    end
    if (!lcr[7]) begin                         // AMB-09
      delta_rtl = 0;
      teri_spec = 0;
      f_clr_ms  = 1;
    end
  endfunction

  // ------------------------------------------------------------------- módem
  function bit mcr_pending(longint unsigned c, output bit [4:0] nxt);
    for (int k = 1; k <= 4; k++) begin
      if (bus_at.exists(c + k) && bus_at[c + k].we && bus_at[c + k].reg_addr() == 5'd4) begin
        nxt = bus_at[c + k].byte_data() & 8'h1F;
        return 1;
      end
    end
    return 0;
  endfunction

  // El monitor publica los seis pines cada vez que cambia alguno.
  function void on_modem(longint unsigned c, modem_item m);
    bit [3:0] nv = {m.dcd, m.ri, m.dsr, m.cts};
    bit       old;
    for (int i = 0; i < 4; i++) begin
      // El primer valor visto es el inicial y no es un cambio.
      if (!pin_seen[i]) begin
        pin_seen[i] = 1;
        pins[i]     = nv[i];
      end else if (pins[i] !== nv[i]) begin
        old     = pins[i];
        pins[i] = nv[i];
        if (!in_reset) begin
          delta_rtl[i] = 1;                       // el RTL marca cualquier cambio (AMB-05, AMB-08)
          if (i == 2 && (TERI_ON_PIN_RISE ? (!old && nv[i]) : (old && !nv[i])))
            teri_spec = 1;
          mdm_amb_until = c + 6;
          cov_modem(i, nv[i]);
        end
      end
    end
    check_out_pin(c, "RTS", m.rts, 1);
    check_out_pin(c, "DTR", m.dtr, 0);
  endfunction

  // RTS (MCR[1]) y DTR (MCR[0]) contra el último MCR escrito. Por
  // especificación el pin es el complemento del bit (AMB-03).
  function void check_out_pin(longint unsigned c, string nm, bit val, int idx);
    bit [4:0] nxt;
    bit       has_nxt = mcr_pending(c, nxt);
    longint   dt      = longint'(c) - longint'(mcr_wr_at);
    bit       near_wr = (dt <= 4 && dt >= -4);
    bit       ok      = (val === ~mcr[idx]);
    if (!ok && near_wr) ok = (val === ~mcr_prev[idx]);
    if (!ok && has_nxt) ok = (val === ~nxt[idx]);
    if (ok) return;
    if (val === mcr[idx] || (near_wr && val === mcr_prev[idx]) || (has_nxt && val === nxt[idx]))
      known("KNOWN_BUG_AMB03", $sformatf("%s en el ciclo %0d: el DUT saca %0b igual al bit de MCR, la especificación pide el complemento",
                                         nm, c, val));
    else
      err("SCB_PIN", $sformatf("%s en el ciclo %0d vale %0b y no corresponde a ningún MCR escrito", nm, c, val));
  endfunction

  function void cov_modem(int unsigned sig, bit val);
    uart_evt e = new_evt(EV_MDM);
    e.sig    = sig;
    e.rising = val;
    cov_ap.write(e);
  endfunction

  // ----------------------------------------------------- caracteres seriales
  function void on_tx_item(longint unsigned c, ser_item x);
    uart_txexp r;
    bit [7:0]  msk = wl_mask();
    // Carácter que empezó antes de un reset y terminó después: el monitor lo
    // decodifica a medias, no es un carácter del DUT.
    if (cut_by_reset(x)) begin
      n_cut++;
      return;
    end
    if (mcr[4]) begin
      err("SCB_LOOP", $sformatf("stx se movió en loopback (carácter 0x%02h terminado en %0d)", x.data, c));
      return;
    end
    if (x.parity_err || x.frame_err) n_stage2++;
    if (tx_exp.size() == 0) begin
      if (tx_unc > 0) begin
        tx_unc--;                  // era un empuje dudoso y el DUT sí lo aceptó
        n_amb++;
      end else begin
        err("SCB_TX", $sformatf("carácter 0x%02h en stx (ciclo %0d) sin dato en la TX FIFO", x.data, c));
      end
      return;
    end
    r = tx_exp.pop_front();
    n_tx++;
    if (x.data !== r.val) begin
      if (r.alt_v && x.data === (r.alt & msk))
        known("KNOWN_BUG_AMB12", $sformatf("stx en el ciclo %0d: con la TX FIFO llena el DUT sacó 0x%02h (dato nuevo sobre el más antiguo), el modelo esperaba 0x%02h",
                                           c, x.data, r.val));
      else
        err("SCB_TX", $sformatf("carácter en stx terminado en %0d: DUT 0x%02h, modelo 0x%02h", c, x.data, r.val));
    end
    begin
      longint dd = longint'(x.start_edge) - longint'(r.start_pred);
      longint tol = longint'(tol_marks) * longint'(r.dl_snap == 0 ? 1 : r.dl_snap) + 4;
      if (dd > tol || dd < -tol)
        err("SCB_TXT", $sformatf("bit de inicio en stx en el ciclo %0d, el modelo lo esperaba en %0d (tolerancia %0d)",
                                 x.start_edge, r.start_pred, tol));
    end
    // El monitor decodifica con cfg.ser; si no coincide con lo que el modelo
    // cree que tiene el DUT, la secuencia no llamó a cfg.ser.set_format().
    if (check_fmt &&
        (cfg.ser.dl !== int'(r.dl_snap) || cfg.ser.nbits !== 5 + int'(r.lcr_snap[1:0]) ||
         cfg.ser.stb !== r.lcr_snap[2] || cfg.ser.pen !== r.lcr_snap[3] || cfg.ser.eps !== r.lcr_snap[4]))
      err("SCB_FMT", $sformatf("el monitor serie usa DL=%0d nbits=%0d stb=%0b pen=%0b eps=%0b y el DUT tiene DL=%0d LCR[4:0]=%05b (falta cfg.ser.set_format)",
                               cfg.ser.dl, cfg.ser.nbits, cfg.ser.stb, cfg.ser.pen, cfg.ser.eps, r.dl_snap, r.lcr_snap));
    // Se reajusta el fin de la trama con lo que realmente pasó (evita acumular deriva)
    if (r == tx_cur) tx_idle_at = c + rest_cyc(r.lcr_snap, r.dl_snap);
  endfunction

  // Un reset cayó dentro de la trama que describe el item.
  function bit cut_by_reset(ser_item x);
    return (x.start_edge <= rst_assert_at) && (rst_assert_at <= x.end_edge);
  endfunction

  function void on_rx_item(longint unsigned c, ser_item x);
    uart_ent e;
    if (in_reset) return;
    // Con DL = 0 (después de un reset, antes de reprogramar) el receptor no
    // corre: el carácter se pierde. Lo mismo si un reset cortó la trama.
    if (dl == 0 || cut_by_reset(x)) begin
      n_cut++;
      return;
    end
    if (mcr[4]) begin
      n_noise++;                   // ruido en srx durante loopback (V-LB-01)
      return;
    end
    if (x.parity_err || x.frame_err) begin
      n_stage2++;
      `uvm_warning("SCB_STAGE2", $sformatf("carácter con error de línea en srx (ciclo %0d): no se modela en la etapa 1", c))
    end
    ep_rx++;
    e = new(x.data & wl_mask());
    // El DUT empuja el carácter cerca de la mitad del bit de parada, más los
    // 2 flops de sincronización (D-05).
    schedule_rx(c + rx_lat + 2, e);
  endfunction

  function void schedule_rx(longint unsigned t, uart_ent e);
    if (!rx_sched.exists(t)) rx_sched[t] = {};
    rx_sched[t].push_back(e);
  endfunction

  function void rx_push(longint unsigned c, uart_ent e);
    uart_evt ev = new_evt(EV_FIFO);
    ev.is_tx = 0;
    ev.level = rxq.size();
    cov_ap.write(ev);
    if (rxq.size() < 16) begin
      rxq.push_back(e);
    end else begin
      // RX FIFO llena: por especificación la FIFO queda intacta y sube OE.
      // El RTL sobrescribe al más antiguo (AMB-12), se guarda como alternativo.
      oe = 1;
      n_overrun++;
      rxq[0].alt_v = 1;
      rxq[0].alt   = e.val;
    end
    rx_push_at   = c;
    toc_deadline = c + toc_cyc();
  endfunction

  // ---------------------------------------------------- transmisor y tiempos
  function void tx_engine(longint unsigned c);
    uart_ent   e;
    uart_txexp r;
    // 1. el carácter anterior ya terminó
    if (tx_busy && c >= tx_idle_at) tx_busy = 0;
    // 2. un carácter esperado que nunca apareció en stx
    if (tx_exp.size() > 0 && c > tx_exp[0].end_pred + longint'(tol_marks) * dl_eff() + 8) begin
      err("SCB_TX", $sformatf("el carácter 0x%02h previsto para el ciclo %0d nunca salió por stx", tx_exp[0].val, tx_exp[0].start_pred));
      void'(tx_exp.pop_front());
    end
    // 3. sacar el siguiente de la TX FIFO (D-02)
    if (!tx_busy && txq.size() > 0 && dl != 0) begin
      e = txq.pop_front();
      r = new();
      r.val        = e.val & wl_mask();
      r.alt_v      = e.alt_v;
      r.alt        = e.alt;
      r.lcr_snap   = lcr[4:0];
      r.dl_snap    = dl;
      r.start_pred = c + tx_start_marks * dl_eff();
      r.end_pred   = r.start_pred + frame_cyc();
      tx_busy    = 1;
      tx_cur     = r;
      tx_idle_at = r.end_pred;
      tx_pop_at  = c;
      if (mcr[4]) begin
        uart_ent lb = new(r.val);   // new() no se puede pasar directo como argumento
        // Loopback: stx queda en 1 y el carácter vuelve por el receptor, sin
        // pasar por los 2 flops de sincronización.
        schedule_rx(r.start_pred + pre_stop_cyc() + rx_lat, lb);
      end else begin
        tx_exp.push_back(r);
      end
    end
  endfunction

  function void timers(longint unsigned c);
    if (rxq.size() == 0) toc_deadline = c + toc_cyc();
    if (!thre && txq.size() == 0 && c >= thre_deadline)                 thre = 1;
    if (!temt && txq.size() == 0 && !tx_busy && c >= thre_deadline)     temt = 1;
  endfunction

  // -------------------------------------------------------------- interrupciones
  // Mismas reglas que el RTL (uart_regs.v): una fuente queda pendiente cuando
  // su condición sube, y se limpia por la acción de software que dice la
  // especificación (4.3).
  function void update_ints(longint unsigned c);
    bit rls_i  = ier[2] && oe;
    bit rda_i  = ier[0] && (rxq.size() >= tl_val());
    bit thre_i = ier[1] && thre;
    bit ms_i   = ier[3] && (|delta_rtl);          // el RTL usa su propio MSR[3:0]
    bit ti_i   = ier[0] && (rxq.size() > 0) && (c >= toc_deadline);

    rls_pnd  = f_clr_rls  ? 1'b0 : (rls_i  && !rls_d)  ? 1'b1 : (rls_pnd  && ier[2]);
    rda_pnd  = f_clr_rda  ? 1'b0 : (rda_i  && !rda_d)  ? 1'b1 : (rda_pnd  && ier[0]);
    thre_pnd = f_clr_thre ? 1'b0 : (thre_i && !thre_d) ? 1'b1 : (thre_pnd && ier[1]);
    ms_pnd   = f_clr_ms   ? 1'b0 : (ms_i   && !ms_d)   ? 1'b1 : (ms_pnd   && ier[3]);
    ti_pnd   = f_clr_ti   ? 1'b0 : (ti_i   && !ti_d)   ? 1'b1 : (ti_pnd   && ier[0]);

    rls_d = rls_i; rda_d = rda_i; thre_d = thre_i; ms_d = ms_i; ti_d = ti_i;
    int_exp = rls_pnd | rda_pnd | ti_pnd | thre_pnd | ms_pnd;
  endfunction

  function void check_int(longint unsigned c);
    if (int_exp !== int_exp_prev) begin
      int_amb_until = c + int_tol;
      if (int_exp) int_rise_at = c;
    end
    int_exp_prev = int_exp;
    if (!int_check_en || !int_obs_valid) return;
    if (c <= int_amb_until || irq_ambiguous(c)) return;
    n_irq_checks++;
    if (int_obs !== int_exp) begin
      if (!int_mis)       // un solo mensaje por desacuerdo
        err("SCB_IRQ", $sformatf("int_o en el ciclo %0d: DUT %0b, modelo %0b", c, int_obs, int_exp));
      int_mis = 1;
    end else begin
      int_mis = 0;
    end
  endfunction

  // ------------------------------------------------------- un ciclo de reloj
  function void step(longint unsigned c);
    wb_item t = bus_at.exists(c) ? bus_at[c] : null;
    f_clr_rls = 0; f_clr_rda = 0; f_clr_thre = 0; f_clr_ms = 0; f_clr_ti = 0;

    // Reset asíncrono, activo en alto. Se procesa antes que el módem para que
    // RTS y DTR se comparen contra el MCR ya en su valor de reset.
    if (rst_at.exists(c)) begin
      if (rst_at[c]) begin
        rst_assert_at = c;
        if (!in_reset) begin
          uart_evt e = new_evt(EV_RST);
          e.busy = tx_busy || (txq.size() > 0) || (rxq.size() > 0) || (rx_sched.size() > 0);
          cov_ap.write(e);
        end
        in_reset = 1;
      end else begin
        in_reset = 0;
      end
    end
    if (in_reset) apply_reset(c);

    // Los pines de módem y int_o se siguen incluso durante el reset
    if (mdm_at.exists(c))
      for (int k = 0; k < mdm_at[c].size(); k++) on_modem(c, mdm_at[c][k]);
    if (irq_at.exists(c)) begin
      int_obs       = irq_at[c];
      int_obs_valid = 1;
    end
    if (in_reset) begin
      cleanup(c);
      return;
    end

    // Cargas programadas de la RX FIFO
    if (rx_sched.exists(c))
      for (int k = 0; k < rx_sched[c].size(); k++) rx_push(c, rx_sched[c][k]);

    // Caracteres vistos en la línea serie
    if (tx_at.exists(c)) on_tx_item(c, tx_at[c]);
    if (rx_at.exists(c)) on_rx_item(c, rx_at[c]);

    // Acceso al bus
    if (t != null) do_bus(c, t);

    // Transmisor, temporizadores e interrupciones
    tx_engine(c);
    timers(c);
    update_ints(c);
    check_int(c);

    // Fin de episodio (cg_traffic)
    if (ep_at.exists(c)) begin
      uart_evt e = new_evt(EV_EPI);
      e.dir    = (ep_tx > 0 && ep_rx > 0) ? DIR_BOTH : (ep_rx > 0) ? DIR_RX : DIR_TX;
      e.nchars = (ep_tx > ep_rx) ? ep_tx : ep_rx;
      cov_ap.write(e);
      ep_tx = 0;
      ep_rx = 0;
    end
    cleanup(c);
  endfunction

  function void cleanup(longint unsigned c);
    if (bus_at.exists(c))  bus_at.delete(c);
    if (rst_at.exists(c))  rst_at.delete(c);
    if (tx_at.exists(c))   tx_at.delete(c);
    if (rx_at.exists(c))   rx_at.delete(c);
    if (mdm_at.exists(c))  mdm_at.delete(c);
    if (irq_at.exists(c))  irq_at.delete(c);
    if (ep_at.exists(c))   ep_at.delete(c);
    if (rx_sched.exists(c)) rx_sched.delete(c);
  endfunction

  // ------------------------------------------------------------------- cierre
  function void check_phase(uvm_phase phase);
    while (next_c <= last_now) begin
      step(next_c);
      next_c++;
    end
    if (tx_exp.size() != 0)
      err("SCB_END", $sformatf("%0d caracteres esperados en stx nunca salieron", tx_exp.size()));
    if (tx_at.size() != 0 || rx_at.size() != 0)
      err("SCB_END", $sformatf("quedaron sin procesar %0d caracteres de stx y %0d de srx", tx_at.size(), rx_at.size()));
    if (rx_sched.size() != 0)
      err("SCB_END", $sformatf("%0d cargas de la RX FIFO sin hacer", rx_sched.size()));
  endfunction

  function void report_phase(uvm_phase phase);
    int unsigned n_kn = 0;
    string       ids  = "";
    string       msg;
    foreach (n_known[k]) begin
      n_kn += n_known[k];
      ids   = {ids, $sformatf("\n    %s : %0d", k, n_known[k])};
    end
    msg = $sformatf("\nResumen del scoreboard:\n  caracteres TX comparados : %0d\n  caracteres RX comparados : %0d\n  lecturas comparadas      : %0d\n  ciclos de int_o          : %0d\n  omitidos por ambigüedad  : %0d\n  ruido en loopback        : %0d\n  cortados por un reset    : %0d\n  lecturas de RBR vacía    : %0d\n  overruns                 : %0d\n  TX FIFO llena            : %0d\n  errores conocidos        : %0d%s\n  errores                  : %0d",
                    n_tx, n_rx, n_reads, n_irq_checks, n_amb, n_noise, n_cut,
                    n_rbr_empty, n_overrun, n_tx_full, n_kn, ids, n_errors);
    `uvm_info("SCB", msg, UVM_NONE)
  endfunction

endclass : uart_scoreboard