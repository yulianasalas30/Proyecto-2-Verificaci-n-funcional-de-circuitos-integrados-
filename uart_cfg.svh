
typedef enum {DIR_TX, DIR_RX, DIR_BOTH} uart_dir_e;

// -----------------------------------------------------------------------------
class uart_wb_agent_cfg extends uvm_object;
  `uvm_object_utils(uart_wb_agent_cfg)
  virtual wb_if           vif;
  uvm_active_passive_enum is_active = UVM_ACTIVE;
  int unsigned gap_max         = 4;   // ciclos libres antes de cada transferencia
  int unsigned sel_illegal_pct = 1;   // transferencias con wb_sel_i ilegal
  function new(string name = "uart_wb_agent_cfg"); super.new(name); endfunction
  function int unsigned pick_delay();
    return $urandom_range(gap_max);
  endfunction
endclass

// -----------------------------------------------------------------------------
class uart_ser_agent_cfg extends uvm_object;
  `uvm_object_utils(uart_ser_agent_cfg)
  virtual uart_ser_if     vif;
  uvm_active_passive_enum is_active = UVM_ACTIVE;
  // Formato vigente. Lo actualiza la secuencia virtual al reprogramar el DUT.
  int unsigned nbits = 8;     // largo del carácter: 5 a 8
  bit          stb, pen, eps; // 2 bits de parada, paridad habilitada, paridad par
  int unsigned dl    = 1;     // divisor: un bit dura 16 x dl ciclos
  bit          loop;          // DUT en loopback
  int unsigned gap_max        = 2;    // bits de reposo antes de cada carácter
  int unsigned loop_noise_pct = 50;   // tráfico en srx con el DUT en loopback

  function new(string name = "uart_ser_agent_cfg"); super.new(name); endfunction
  function void set_format(int unsigned n, bit s, bit p, bit e, int unsigned d, bit l);
    nbits = n; stb = s; pen = p; eps = e; dl = d; loop = l;
  endfunction
endclass

// -----------------------------------------------------------------------------
class modem_agent_cfg extends uvm_object;
  `uvm_object_utils(modem_agent_cfg)
  virtual modem_if        vif;
  virtual wb_if           irq_vif;   // para observar int_o
  uvm_active_passive_enum is_active = UVM_ACTIVE;
  int unsigned toggle_pct = 10;      // episodios con cambios en cts, dsr, ri, dcd
  function new(string name = "modem_agent_cfg"); super.new(name); endfunction
endclass

// -----------------------------------------------------------------------------
class uart_scb_cfg extends uvm_object;
  `uvm_object_utils(uart_scb_cfg)
  bit waive_bugs = 1;  // AMB-03, 04 y 05 conocidos: reportar como UVM_WARNING
  function new(string name = "uart_scb_cfg"); super.new(name); endfunction
endclass

// -----------------------------------------------------------------------------
// Knobs de estímulo (los usan la secuencia virtual y uart_line_cfg).
class uart_stim_cfg extends uvm_object;
  `uvm_object_utils(uart_stim_cfg)
  int unsigned episodes       = 12;
  int unsigned nchars_min     = 1;
  int unsigned nchars_max     = 20;
  int unsigned slow_chars_max = 4;   // caracteres por episodio si DL >= 256
  int unsigned wls_w[]        = '{25, 25, 25, 25};        // 5, 6, 7 y 8 bits
  int unsigned stb_pct        = 50;   // 2 bits de parada
  int unsigned pen_pct        = 50;   // paridad habilitada
  int unsigned eps_pct        = 50;   // paridad par
  int unsigned dl_w[]         = '{20, 60, 10, 10};        // DL = 1, 2-16, 17-255, 256-2048
  int unsigned tl_w[]         = '{25, 25, 25, 25};        // nivel de disparo 1, 4, 8, 14
  int unsigned ier_thre_pct   = 50;
  int unsigned ier_rls_pct    = 50;
  int unsigned ier_ms_pct     = 50;
  int unsigned mcr_bit_pct    = 50;   // cada bit DTR, RTS, OUT1, OUT2
  int unsigned loop_pct       = 20;   // episodios en loopback
  int unsigned dir_w[]        = '{20, 20, 60};            // solo TX, solo RX, ambas
  int unsigned svc_delay_min  = 0;    // retraso de atención, en tiempos de carácter
  int unsigned svc_delay_max  = 8;
  int unsigned rst_pct        = 1;    // reset asíncrono a mitad de episodio
  function new(string name = "uart_stim_cfg"); super.new(name); endfunction
endclass

// -----------------------------------------------------------------------------
// Configuración aleatoria del DUT para un "episodio" de la prueba base.
class uart_line_cfg extends uvm_object;
  `uvm_object_utils(uart_line_cfg)
  rand bit [1:0]    wls;         // LCR[1:0]: 0 = 5 bits ... 3 = 8 bits
  rand bit          stb;         // LCR[2]
  rand bit          pen;         // LCR[3]
  rand bit          eps;         // LCR[4]
  rand bit [15:0]   dl;          // {DLM, DLL}
  rand bit [1:0]    tl;          // FCR[7:6]
  rand bit          ier_thre, ier_rls, ier_ms;
  rand bit          dtr, rts, out1, out2;
  rand bit          loop;        // MCR[4]
  rand uart_dir_e   dir;
  rand int unsigned nchars;
  rand bit          do_reset;
  uart_stim_cfg     stim;

  constraint c_wls { wls dist { 0 := stim.wls_w[0], 1 := stim.wls_w[1],
                                2 := stim.wls_w[2], 3 := stim.wls_w[3] }; }
  constraint c_lcr { stb dist { 1 := stim.stb_pct, 0 := 100 - stim.stb_pct };
                     pen dist { 1 := stim.pen_pct, 0 := 100 - stim.pen_pct };
                     eps dist { 1 := stim.eps_pct, 0 := 100 - stim.eps_pct }; }
  constraint c_dl  { dl dist { 1          := stim.dl_w[0],
                               [2:16]     :/ stim.dl_w[1],
                               [17:255]   :/ stim.dl_w[2],
                               [256:2048] :/ stim.dl_w[3] }; }
  constraint c_tl  { tl dist { 0 := stim.tl_w[0], 1 := stim.tl_w[1],
                               2 := stim.tl_w[2], 3 := stim.tl_w[3] }; }
  constraint c_ier { ier_thre dist { 1 := stim.ier_thre_pct, 0 := 100 - stim.ier_thre_pct };
                     ier_rls  dist { 1 := stim.ier_rls_pct,  0 := 100 - stim.ier_rls_pct };
                     ier_ms   dist { 1 := stim.ier_ms_pct,   0 := 100 - stim.ier_ms_pct }; }
  constraint c_mcr { dtr  dist { 1 := stim.mcr_bit_pct, 0 := 100 - stim.mcr_bit_pct };
                     rts  dist { 1 := stim.mcr_bit_pct, 0 := 100 - stim.mcr_bit_pct };
                     out1 dist { 1 := stim.mcr_bit_pct, 0 := 100 - stim.mcr_bit_pct };
                     out2 dist { 1 := stim.mcr_bit_pct, 0 := 100 - stim.mcr_bit_pct };
                     loop dist { 1 := stim.loop_pct,    0 := 100 - stim.loop_pct }; }
  constraint c_dir { dir dist { DIR_TX   := stim.dir_w[0],
                                DIR_RX   := stim.dir_w[1],
                                DIR_BOTH := stim.dir_w[2] };
                     loop -> (dir == DIR_TX); }
  constraint c_chars { nchars inside {[stim.nchars_min : stim.nchars_max]};
                       (dl >= 256) -> (nchars <= stim.slow_chars_max); }
  constraint c_evts { do_reset dist { 1 := stim.rst_pct, 0 := 100 - stim.rst_pct }; }

  function new(string name = "uart_line_cfg"); super.new(name); endfunction
  function int unsigned nbits(); return 5 + wls; endfunction
  function bit [7:0] lcr_val(bit dlab);
    return {dlab, 2'b00, eps, pen, stb, wls};
  endfunction
  function bit [7:0] fcr_val();
    return {tl, 3'b000, 2'b11, 1'b0};
  endfunction
  function bit [7:0] ier_val();
    return {4'h0, ier_ms, ier_rls, ier_thre, 1'b1};
  endfunction
  function bit [7:0] mcr_val();
    return {3'b000, loop, out2, out1, rts, dtr};
  endfunction
  // Ciclos de reloj de un carácter completo: inicio, datos, paridad y parada.
  function int unsigned char_cycles();
    int unsigned b = 16 * dl;
    int unsigned stop = !stb ? b : (wls == 0) ? (3 * b) / 2 : 2 * b;
    return (1 + nbits() + pen) * b + stop;
  endfunction
  function string convert2string();
    return $sformatf("WLS=%0d STB=%0d PEN=%0d EPS=%0d DL=%0d TL=%0d IER=0x%02h MCR=0x%02h dir=%s caracteres=%0d reset=%0d",
                     wls, stb, pen, eps, dl, tl, ier_val(), mcr_val(),
                     dir.name(), nchars, do_reset);
  endfunction
endclass

// -----------------------------------------------------------------------------
// Configuración del ambiente: agrupa todas las demás y lee los plusargs.
class uart_env_cfg extends uvm_object;
  `uvm_object_utils(uart_env_cfg)
  uart_wb_agent_cfg  wb;
  uart_ser_agent_cfg ser;
  modem_agent_cfg    mdm;
  uart_scb_cfg       scb;
  uart_stim_cfg      stim;
  uart_line_cfg      line;       // la secuencia virtual la aleatoriza en cada episodio
  bit                print_en = 1;
  string             knob_rows[$];

  function new(string name = "uart_env_cfg");
    super.new(name);
    wb   = uart_wb_agent_cfg::type_id::create("wb");
    ser  = uart_ser_agent_cfg::type_id::create("ser");
    mdm  = modem_agent_cfg::type_id::create("mdm");
    scb  = uart_scb_cfg::type_id::create("scb");
    stim = uart_stim_cfg::type_id::create("stim");
    line = uart_line_cfg::type_id::create("line");
    line.stim = stim;
  endfunction

  // ---------------------------------------------------------- utilidades
  local function bit get_str(string name, output string val);
    uvm_cmdline_processor clp = uvm_cmdline_processor::get_inst();
    return clp.get_arg_value({"+", name, "="}, val) != 0;
  endfunction

  // Rellena con espacios a la derecha (VCS limita el ancho de campo a 20).
  local function string pad(string s, int unsigned w);
    while (s.len() < w) s = {s, " "};
    return s;
  endfunction

  local function void add_row(string name, string val, bit found);
    knob_rows.push_back({"  +", pad(name, 24), " = ", pad(val, 24), found ? "plusarg" : "defecto"});
  endfunction

  local function void knob_int(string name, ref int unsigned v);
    string s;
    bit    found = get_str(name, s);
    if (found) v = s.atoi();
    add_row(name, $sformatf("%0d", v), found);
  endfunction

  local function void knob_bit(string name, ref bit v);
    int unsigned t = v;
    knob_int(name, t);
    v = (t != 0);
  endfunction

  // Lee una lista "a,b,c" en un arreglo; el número de valores debe coincidir.
  local function void knob_list(string name, ref int unsigned v[]);
    string s, tok, shown;
    bit    found = get_str(name, s);
    if (found) begin
      int idx = 0;
      tok = "";
      for (int i = 0; i <= s.len(); i++) begin
        if (i == s.len() || s[i] == ",") begin
          if (idx < v.size()) v[idx] = tok.atoi();
          idx++;
          tok = "";
        end else begin
          tok = {tok, s.substr(i, i)};
        end
      end
      if (idx != v.size())
        `uvm_fatal("KNOB", $sformatf("+%s necesita %0d valores separados por comas, recibió %0d",
                                     name, v.size(), idx))
    end
    shown = "";
    foreach (v[i]) shown = {shown, (i == 0) ? "" : ",", $sformatf("%0d", v[i])};
    add_row(name, shown, found);
  endfunction

  local function void check_weights(string name, int unsigned v[]);
    int unsigned tot = 0;
    foreach (v[i]) tot += v[i];
    if (tot == 0) `uvm_fatal("KNOB", $sformatf("+%s: todos los pesos son 0", name))
  endfunction

  local function void check_pct(string name, int unsigned v);
    if (v > 100) `uvm_fatal("KNOB", $sformatf("+%s=%0d: debe estar entre 0 y 100", name, v))
  endfunction

  // ---------------------------------------------------- único punto de lectura
  function void parse_plusargs();
    knob_rows.delete();

    // Estímulo (secuencias)
    knob_int("UART_SEQ_EPISODES",       stim.episodes);
    knob_int("UART_NCHARS_MIN",         stim.nchars_min);
    knob_int("UART_NCHARS_MAX",         stim.nchars_max);
    knob_int("UART_SEQ_SLOW_CHARS_MAX", stim.slow_chars_max);
    knob_list("UART_LCR_WLS_W", stim.wls_w);   check_weights("UART_LCR_WLS_W", stim.wls_w);
    knob_int("UART_LCR_STB_PCT",        stim.stb_pct);
    knob_int("UART_LCR_PEN_PCT",        stim.pen_pct);
    knob_int("UART_LCR_EPS_PCT",        stim.eps_pct);
    knob_list("UART_DL_W",      stim.dl_w);    check_weights("UART_DL_W",      stim.dl_w);
    knob_list("UART_FCR_TL_W",  stim.tl_w);    check_weights("UART_FCR_TL_W",  stim.tl_w);
    knob_int("UART_IER_THRE_PCT",       stim.ier_thre_pct);
    knob_int("UART_IER_RLS_PCT",        stim.ier_rls_pct);
    knob_int("UART_IER_MS_PCT",         stim.ier_ms_pct);
    knob_int("UART_MCR_BIT_PCT",        stim.mcr_bit_pct);
    knob_int("UART_MCR_LOOP_PCT",       stim.loop_pct);
    knob_list("UART_DIR_WEIGHTS", stim.dir_w); check_weights("UART_DIR_WEIGHTS", stim.dir_w);
    knob_int("UART_SVC_DELAY_MIN",      stim.svc_delay_min);
    knob_int("UART_SVC_DELAY_MAX",      stim.svc_delay_max);
    knob_int("UART_RST_PCT",            stim.rst_pct);

    // Agente Wishbone
    knob_int("UART_WB_GAP_MAX",         wb.gap_max);
    knob_int("UART_WB_SEL_ILLEGAL_PCT", wb.sel_illegal_pct);

    // Agente serie
    knob_int("UART_SER_GAP_MAX",        ser.gap_max);
    knob_int("UART_SER_LOOP_NOISE_PCT", ser.loop_noise_pct);

    // Agente de módem
    knob_int("UART_MDM_TOGGLE_PCT",     mdm.toggle_pct);

    // Scoreboard
    knob_bit("UART_SCB_WAIVE_BUGS",     scb.waive_bugs);

    // Impresión de knobs
    knob_bit("UART_PRINT_KNOBS",        print_en);

    // Validaciones
    check_pct("UART_LCR_STB_PCT", stim.stb_pct);
    check_pct("UART_LCR_PEN_PCT", stim.pen_pct);
    check_pct("UART_LCR_EPS_PCT", stim.eps_pct);
    check_pct("UART_IER_THRE_PCT", stim.ier_thre_pct);
    check_pct("UART_IER_RLS_PCT", stim.ier_rls_pct);
    check_pct("UART_IER_MS_PCT", stim.ier_ms_pct);
    check_pct("UART_MCR_BIT_PCT", stim.mcr_bit_pct);
    check_pct("UART_MCR_LOOP_PCT", stim.loop_pct);
    check_pct("UART_RST_PCT", stim.rst_pct);
    check_pct("UART_WB_SEL_ILLEGAL_PCT", wb.sel_illegal_pct);
    check_pct("UART_SER_LOOP_NOISE_PCT", ser.loop_noise_pct);
    check_pct("UART_MDM_TOGGLE_PCT", mdm.toggle_pct);
    if (stim.nchars_min == 0 || stim.nchars_min > stim.nchars_max)
      `uvm_fatal("KNOB", "Se requiere 1 <= UART_NCHARS_MIN <= UART_NCHARS_MAX")
    if (stim.slow_chars_max == 0)
      `uvm_fatal("KNOB", "UART_SEQ_SLOW_CHARS_MAX debe ser >= 1")
    if (stim.svc_delay_min > stim.svc_delay_max)
      `uvm_fatal("KNOB", "Se requiere UART_SVC_DELAY_MIN <= UART_SVC_DELAY_MAX")
  endfunction

  function void print_knobs();
    string s = "\nKnobs del ambiente (valor y origen):\n";
    if (!print_en) return;
    foreach (knob_rows[i]) s = {s, knob_rows[i], "\n"};
    `uvm_info("KNOBS", s, UVM_NONE)
  endfunction
endclass
