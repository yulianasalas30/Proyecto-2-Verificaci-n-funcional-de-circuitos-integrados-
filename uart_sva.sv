`timescale 1ns/1ps
`include "uart_defines.v"

module uart_sva (
  input logic                         wb_clk_i,
  input logic                         wb_rst_i,
  input logic [`UART_ADDR_WIDTH-1:0]  wb_adr_i,
  input logic [`UART_DATA_WIDTH-1:0]  wb_dat_i,
  input logic [`UART_DATA_WIDTH-1:0]  wb_dat_o,
  input logic [3:0]                   wb_sel_i,
  input logic                         wb_we_i,
  input logic                         wb_stb_i,
  input logic                         wb_cyc_i,
  input logic                         wb_ack_o,
  input logic                         int_o,
  input logic                         stx_pad_o,
  input logic                         rts_pad_o,
  input logic                         dtr_pad_o
);

  // copia de LCR, MCR y DL 

  // escritura completada el maestro mantiene adr, sel y dato hasta ver ack.
  wire       wr   = wb_cyc_i && wb_stb_i && wb_we_i && wb_ack_o;

  // Con sel ilegal el RTL usa el carril [7:0] y la dirección base (AMB-06).
  function automatic bit [1:0] sel_lsb(bit [3:0] s);
    case (s)
      4'b1000: return 2'd0;
      4'b0100: return 2'd1;
      4'b0010: return 2'd2;
      4'b0001: return 2'd3;
      default: return 2'd0;
    endcase
  endfunction

  function automatic bit [7:0] sel_byte(bit [3:0] s, bit [31:0] d);
    case (s)
      4'b1000: return d[31:24];
      4'b0100: return d[23:16];
      4'b0010: return d[15:8];
      default: return d[7:0];
    endcase
  endfunction

  wire [4:0] idx   = {wb_adr_i[4:2], sel_lsb(wb_sel_i)};   // 0..7 = registros de 8 bits
  wire [7:0] wbyte = sel_byte(wb_sel_i, wb_dat_i);

  logic [7:0]  lcr_sh;          // copia de LCR
  logic [4:0]  mcr_sh;          // copia de MCR[4:0]
  logic [15:0] dl_sh;           // copia del divisor {DLM, DLL}
  logic        thr_written;     // ya se escribió THR desde el reset
  logic        ier_written;     // ya se escribió IER desde el reset
  int unsigned low_cnt;         // ciclos seguidos con stx en 0

  wire dlab   = lcr_sh[7];
  wire wr_thr = wr && idx == 0 && !dlab;
  wire wr_ier = wr && idx == 1 && !dlab;
  wire wr_mcr = wr && idx == 4;

  always_ff @(posedge wb_clk_i or posedge wb_rst_i)
    if (wb_rst_i) begin
      lcr_sh      <= 8'h03;
      mcr_sh      <= '0;
      dl_sh       <= '0;
      thr_written <= 1'b0;
      ier_written <= 1'b0;
      low_cnt     <= 0;
    end else begin
      if (wr && idx == 3)          lcr_sh       <= wbyte;
      if (wr_mcr)                  mcr_sh       <= wbyte[4:0];
      if (wr && idx == 0 &&  dlab) dl_sh[7:0]   <= wbyte;
      if (wr && idx == 1 &&  dlab) dl_sh[15:8]  <= wbyte;
      if (wr_thr)                  thr_written  <= 1'b1;
      if (wr_ier)                  ier_written  <= 1'b1;
      low_cnt <= stx_pad_o ? 0 : low_cnt + 1;
    end

  default clocking cb @(posedge wb_clk_i); endclocking
  default disable iff (wb_rst_i);

  // wishbone
  // A-WB-01: el maestro mantiene la transferencia estable hasta recibir ack.
  property p_wb_master_hold;
    (wb_cyc_i && wb_stb_i && !wb_ack_o) |=>
      (wb_stb_i && $stable(wb_adr_i) && $stable(wb_we_i) && $stable(wb_sel_i) &&
       (!wb_we_i || $stable(wb_dat_i)));
  endproperty
  a_wb_master_hold: assert property (p_wb_master_hold)
    else $error("A-WB-01: el maestro cambió la transferencia antes de ack");
  c_wb_master_hold: cover property (wb_cyc_i && wb_stb_i && !wb_ack_o ##1 wb_ack_o);

  // A-WB-02: toda transferencia recibe ack en 4 ciclos como máximo.
  a_wb_ack: assert property ((wb_cyc_i && wb_stb_i) |-> ##[0:4] wb_ack_o)
    else $error("A-WB-02: transferencia sin ack en 4 ciclos");
  c_wb_ack: cover property (wb_cyc_i && wb_stb_i && !wb_ack_o ##2 wb_ack_o);

  // A-WB-03: salidas sin X fuera de reset; dato sin X en el ack de una lectura.
  a_no_x: assert property (!$isunknown({wb_ack_o, int_o, stx_pad_o, rts_pad_o, dtr_pad_o}))
    else $error("A-WB-03: ack, int_o, stx, rts o dtr con X o Z");
  a_rd_no_x: assert property ((wb_ack_o && !wb_we_i) |-> !$isunknown(wb_dat_o))
    else $error("A-WB-03: wb_dat_o con X en una lectura");

  // A-WB-04: el maestro no manda X en una transferencia (lo garantiza el ambiente).
  m_wb_no_x: assume property ((wb_cyc_i && wb_stb_i) |-> !$isunknown({wb_adr_i, wb_we_i, wb_sel_i, wb_dat_i}))
    else $error("A-WB-04: el maestro mandó X en adr, we, sel o dat_i");

  // serie TX 

  // A-TX-01: desde el reset hasta la primera escritura a THR, stx está en reposo.
  a_tx_idle: assert property (!(thr_written || wr_thr) |-> stx_pad_o)
    else $error("A-TX-01: stx en 0 antes de escribir THR");
  c_tx_first: cover property (thr_written && $fell(stx_pad_o));

  // A-TX-02: cada bit dura 16 x DL ciclos. Se revisa en cada tramo en 0: el
  // bit de inicio más los datos en 0 que lo siguen duran un múltiplo exacto
  // de 16 x DL. Los tramos en 1 incluyen el reposo, que no tiene largo fijo.
  a_tx_bit: assert property (($rose(stx_pad_o) && dl_sh != 0) |-> (low_cnt % (16 * dl_sh) == 0))
    else $error("A-TX-02: tramo en 0 de %0d ciclos, no es múltiplo de 16 x DL = %0d",
                low_cnt, 16 * dl_sh);
  c_tx_bit: cover property ($rose(stx_pad_o) && dl_sh > 1);

  // A-LB-01: en loopback stx queda en 1.
  a_lb_stx: assert property ((mcr_sh[4] && !wr_mcr) |-> stx_pad_o)
    else $error("A-LB-01: stx en 0 con el DUT en loopback");
  c_lb: cover property (mcr_sh[4] && thr_written);

  // módem 

  // A-MDM-01: rts y dtr solo cambian después de escribir MCR (dirección 4).
  a_mdm_change: assert property ($changed({rts_pad_o, dtr_pad_o}) |->
                                 (wr_mcr || $past(wr_mcr) || $past(wr_mcr, 2)))
    else $error("A-MDM-01: rts o dtr cambió sin una escritura a MCR");
  c_mdm_change: cover property ($changed({rts_pad_o, dtr_pad_o}));

  // A-MDM-02: al salir de reset rts y dtr están inactivos (en 1).
  // Error conocido del DUT (AMB-03): pone el pin igual al bit, así que se
  // espera que esta aserción falle en cada reset.
  a_mdm_reset: assert property ($fell(wb_rst_i) |-> (rts_pad_o && dtr_pad_o))
    else $error("A-MDM-02 (AMB-03, error conocido del DUT): rts=%0d dtr=%0d al salir de reset",
                rts_pad_o, dtr_pad_o);

  // interrupción 

  // A-INT-01: después del reset, int_o está en 0 hasta la primera escritura a IER.
  a_int_reset: assert property (!ier_written |-> !int_o)
    else $error("A-INT-01: int_o en 1 antes de escribir IER");
  c_int_first: cover property (ier_written && $rose(int_o));

  // A-INT-02: int_o solo baja en los 3 ciclos siguientes a un ack (o por reset).
  a_int_fall: assert property ($fell(int_o) |->
                               (wb_ack_o || $past(wb_ack_o) || $past(wb_ack_o, 2) || $past(wb_ack_o, 3)))
    else $error("A-INT-02: int_o bajó sin un acceso Wishbone");
  c_int_fall: cover property ($fell(int_o));

endmodule : uart_sva
