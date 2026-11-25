// uart_cov.svh

class uart_coverage extends uvm_subscriber #(uart_evt);
  `uvm_component_utils(uart_coverage)

  // Duración de un carácter en ciclos de reloj con la configuración del evento:
  // inicio + datos + paridad + parada, a 16 × DL ciclos por bit.
  function longint unsigned char_cyc(uart_evt e);
    int unsigned bits = 1 + (5 + e.wls) + e.pen + (e.stb ? 2 : 1);
    return longint'(bits) * 16 * longint'(e.dl == 0 ? 1 : e.dl);
  endfunction

  // Clase de retraso de atención de una interrupción: 0 rápida, 1 intermedia, 2 lenta.
  function int unsigned delay_cls(uart_evt e);
    longint unsigned cc = char_cyc(e);
    if (e.delay < cc)      return 0;
    if (e.delay >= 8 * cc) return 2;
    return 1;
  endfunction

  // Configuración del episodio (se muestrea al terminar de programar el MCR).
  covergroup cg_cfg with function sample(uart_evt e);
    option.per_instance = 1;
    cp_wls: coverpoint e.wls {
      bins bits5 = {2'd0};
      bins bits6 = {2'd1};
      bins bits7 = {2'd2};
      bins bits8 = {2'd3};
    }
    cp_stb: coverpoint e.stb {
      bins uno  = {1'b0};
      bins dos  = {1'b1};
    }
    cp_par: coverpoint {e.pen, e.eps} {
      bins ninguna = {2'b00, 2'b01};
      bins impar   = {2'b10};
      bins par     = {2'b11};
    }
    cp_dl: coverpoint e.dl {
      bins uno    = {1};
      bins bajo   = {[2:16]};
      bins medio  = {[17:255]};
      bins alto   = {[256:2048]};
    }
    cp_tl: coverpoint e.tl_sel {
      bins tl1  = {2'd0};
      bins tl4  = {2'd1};
      bins tl8  = {2'd2};
      bins tl14 = {2'd3};
    }
    cp_ier_thre: coverpoint e.ier[1];
    cp_ier_rls:  coverpoint e.ier[2];
    cp_ier_ms:   coverpoint e.ier[3];
    cp_loop:     coverpoint e.loop;
    x_wls_stb_par: cross cp_wls, cp_stb, cp_par;
    x_dl_wls:      cross cp_dl, cp_wls;
  endgroup

  // Tráfico de cada episodio (se muestrea al terminar el episodio).
  covergroup cg_traffic with function sample(uart_evt e);
    option.per_instance = 1;
    cp_dir: coverpoint e.dir {
      bins tx   = {DIR_TX};
      bins rx   = {DIR_RX};
      bins ambas = {DIR_BOTH};
    }
    cp_nchars: coverpoint e.nchars {
      bins uno   = {1};
      bins medio = {[2:16]};
      bins muchos = {[17:$]};
    }
    cp_loop: coverpoint e.loop;
    x_dir_loop: cross cp_dir, cp_loop {
      // En loopback el episodio solo tiene dirección TX: lo escrito en THR
      // vuelve por RBR y srx se ignora.
      ignore_bins loop_solo_tx = binsof(cp_dir) intersect {DIR_RX, DIR_BOTH} &&
                                 binsof(cp_loop) intersect {1};
    }
  endgroup

  // Nivel de cada FIFO en el momento de la operación (nivel antes de ella).
  covergroup cg_fifo with function sample(uart_evt e);
    option.per_instance = 1;
    cp_fifo: coverpoint e.is_tx {
      bins tx = {1'b1};
      bins rx = {1'b0};
    }
    cp_level: coverpoint e.level {
      bins vacia = {0};
      bins medio = {[1:15]};
      bins llena = {16};
    }
    x_fifo_level: cross cp_fifo, cp_level;
  endgroup

  // Lecturas de IIR: causa, fuentes pendientes, nivel de disparo y retraso.
  covergroup cg_int with function sample(uart_evt e);
    option.per_instance = 1;
    cp_id: coverpoint e.iid {
      bins rls  = {4'b0110};
      bins rda  = {4'b0100};
      bins ti   = {4'b1100};
      bins thre = {4'b0010};
      bins ms   = {4'b0000};
    }
    cp_npend: coverpoint e.npend {
      bins una    = {1};
      bins dos    = {2};
      bins tres_o_mas = {[3:$]};
    }
    cp_tl: coverpoint e.tl_sel {
      bins tl1  = {2'd0};
      bins tl4  = {2'd1};
      bins tl8  = {2'd2};
      bins tl14 = {2'd3};
    }
    cp_delay: coverpoint delay_cls(e) {
      bins rapida = {0};
      bins lenta  = {2};
    }
    x_id_npend: cross cp_id, cp_npend;
    x_id_tl: cross cp_id, cp_tl {
      // Con nivel de disparo 1 el RDA salta con el primer carácter, así que
      // el timeout no puede darse.
      ignore_bins ti_con_tl1 = binsof(cp_id.ti) && binsof(cp_tl.tl1);
    }
  endgroup

  // Cambios en las entradas del módem.
  covergroup cg_modem with function sample(uart_evt e);
    option.per_instance = 1;
    cp_signal: coverpoint e.sig {
      bins cts = {0};
      bins dsr = {1};
      bins ri  = {2};
      bins dcd = {3};
    }
    cp_edge: coverpoint e.rising {
      bins sube = {1'b1};
      bins baja = {1'b0};
    }
    cp_loop: coverpoint e.loop;
    x_signal_edge: cross cp_signal, cp_edge;
    x_signal_loop: cross cp_signal, cp_loop;
  endgroup

  // Accesos al bus Wishbone.
  covergroup cg_wb with function sample(uart_evt e);
    option.per_instance = 1;
    cp_addr: coverpoint e.adr {
      bins reg_[8]  = {[0:7]};
      bins debug1   = {8};
      bins debug2   = {12};
      bins otra     = {[9:11], [13:31]};
    }
    cp_rw: coverpoint e.we {
      bins lectura   = {1'b0};
      bins escritura = {1'b1};
    }
    cp_sel: coverpoint e.sel_ill {
      bins legal   = {1'b0};
      bins ilegal  = {1'b1};
    }
    x_addr_rw: cross cp_addr, cp_rw;
  endgroup

  // Reset: en reposo o con tráfico en curso.
  covergroup cg_rst with function sample(uart_evt e);
    option.per_instance = 1;
    cp_state: coverpoint e.busy {
      bins reposo  = {1'b0};
      bins trafico = {1'b1};
    }
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_cfg     = new();
    cg_traffic = new();
    cg_fifo    = new();
    cg_int     = new();
    cg_modem   = new();
    cg_wb      = new();
    cg_rst     = new();
  endfunction

  // Curva de saturación: cobertura acumulada al final de cada episodio de la
  // prueba base (la secuencia virtual dispara el evento "uart_episode_done").
  task run_phase(uvm_phase phase);
    uvm_event ev = uvm_event_pool::get_global("uart_episode_done");
    int unsigned n = 0;
    forever begin
      ev.wait_trigger();
      n++;
      `uvm_info("COV_CURVE", $sformatf("episodio %0d: cobertura funcional acumulada %6.2f %%", n, total()), UVM_NONE)
    end
  endtask

  function real total();
    return (cg_cfg.get_inst_coverage() + cg_traffic.get_inst_coverage() +
            cg_fifo.get_inst_coverage() + cg_int.get_inst_coverage() +
            cg_modem.get_inst_coverage() + cg_wb.get_inst_coverage() +
            cg_rst.get_inst_coverage()) / 7.0;
  endfunction

  function void write(uart_evt t);
    case (t.kind)
      EV_CFG:  cg_cfg.sample(t);
      EV_EPI:  cg_traffic.sample(t);
      EV_FIFO: cg_fifo.sample(t);
      EV_IIR:  cg_int.sample(t);
      EV_MDM:  cg_modem.sample(t);
      EV_WB:   cg_wb.sample(t);
      EV_RST:  cg_rst.sample(t);
      default: ;
    endcase
  endfunction

  function void report_phase(uvm_phase phase);
    real tot = total();
    `uvm_info("COV", $sformatf("\nCobertura funcional de esta corrida:\n  cg_cfg     : %6.2f %%\n  cg_traffic : %6.2f %%\n  cg_fifo    : %6.2f %%\n  cg_int     : %6.2f %%\n  cg_modem   : %6.2f %%\n  cg_wb      : %6.2f %%\n  cg_rst     : %6.2f %%\n  total   : %6.2f %%",
                               cg_cfg.get_inst_coverage(), cg_traffic.get_inst_coverage(),
                               cg_fifo.get_inst_coverage(), cg_int.get_inst_coverage(),
                               cg_modem.get_inst_coverage(), cg_wb.get_inst_coverage(),
                               cg_rst.get_inst_coverage(), tot), UVM_NONE)
  endfunction
endclass