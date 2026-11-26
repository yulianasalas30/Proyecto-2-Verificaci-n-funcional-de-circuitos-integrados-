#!/bin/bash
#--------
#   MODE     base : prueba base con SEEDS semillas + cobertura fusionada (línea base)
#            full : prueba base con SEEDS semillas + cada archivo cc_*.args de casos
#                   de esquina con CC_SEEDS semillas cada uno + cobertura fusionada
#            one  : una sola simulación con SEED y ARGS y log en pantalla (depuración)
#   SEEDS    cuántas semillas distintas corre la prueba base (cada semilla da un
#            estímulo aleatorio distinto)
#   CC_SEEDS cuántas semillas corre cada caso de esquina (cada cc_*.args)
#   SEED     la semilla de la simulación única del modo "one"
#   ARGS     plusargs extra del modo "one", por ejemplo ARGS="+UART_DIR_WEIGHTS=1,0,0"
#   HOLES    1 = al final lista los huecos de cobertura (qué línea, condición o bin
#            funcional falta cerrar); 0 = solo el resumen
#   JOBS     simulaciones en paralelo (cada una usa una licencia; -licqueue espera)
#   SIM_TIMEOUT  segundos máximos por simulación; una que se cuelga se cuenta como FALLA
#
# Uso:  MODE=base SEEDS=20 ./run.bash
#       MODE=one SEED=7 ARGS="+UART_DIR_WEIGHTS=1,0,0" ./run.bash
#----------------------------
MODE=${MODE:-full}
SEEDS=${SEEDS:-200}
CC_SEEDS=${CC_SEEDS:-5}
SEED=${SEED:-1}
ARGS=${ARGS:-""}
HOLES=${HOLES:-1}
JOBS=${JOBS:-4}
SIM_TIMEOUT=${SIM_TIMEOUT:-1800}
RTL_DIR=${RTL_DIR:-uart16550_proyecto_uvm/rtl}

# Cobertura de código: línea, condición, FSM, toggle, rama y aserciones
CM="line+cond+fsm+tgl+branch+assert"
T0=$(date +%s)

RTL_FILES=""
for f in uart_top uart_wb uart_regs uart_transmitter uart_receiver uart_tfifo \
         uart_rfifo raminfr uart_sync_flops uart_debug_if; do
  RTL_FILES="$RTL_FILES $RTL_DIR/$f.v"
done

# Revisiones previas, para fallar con un mensaje claro
for tool in vcs urg; do
  command -v $tool > /dev/null || { echo "No se encontró '$tool' en el PATH (cargar el entorno de Synopsys)"; exit 1; }
done
for f in $RTL_FILES tb_top.sv; do
  [ -f "$f" ] || { echo "Falta el archivo $f"; exit 1; }
done

# Si los archivos vienen con fin de línea CRLF
sed -i -e 's/\r//g' cm_hier.cfg cc_*.args 2>/dev/null

# La cobertura de código se mide solo dentro del DUT y sus instancias (plan, sección 14)
[ -f cm_hier.cfg ] || echo "+tree tb_top.dut" > cm_hier.cfg
EL=""
[ -f exclude.el ] && EL="-elfile exclude.el"

if [ -n "$UVM_HOME" ] && [ -f "$UVM_HOME/src/uvm.sv" ]; then
  UVM_OPTS="+incdir+$UVM_HOME/src $UVM_HOME/src/uvm.sv $UVM_HOME/src/dpi/uvm_dpi.cc -CFLAGS -DVCS"
else
  UVM_OPTS="-ntb_opts uvm-1.2"
fi

# Se borra todo lo de la corrida anterior: un simv viejo escondería una compilación fallida
rm -rf simv simv.daidir simv.vdb csrc ucli.key urg_all urgReport comp.log urg.log
rm -f base_*.log cc_*_*.log

echo "=== Compilación ==="
vcs -full64 -licqueue -sverilog -timescale=1ns/1ps +vcs+flush+all -debug_access+r+w \
    $UVM_OPTS +incdir+$RTL_DIR +incdir+. \
    -cm $CM -cm_hier cm_hier.cfg -l comp.log \
    $RTL_FILES tb_top.sv > /dev/null 2>&1
if [ ! -x simv ]; then
  echo "La compilación falló:"; grep -E "Error" -A6 comp.log | head -60; exit 1
fi
grep -E "^(Warning|Lint)-" comp.log | sort | uniq -c
echo "(compilación: $(( $(date +%s) - T0 )) s)"

# Corre una simulación y resume el resultado en una línea.
# Uso: run <nombre> <semilla> [plusargs...]
run() {
  name=$1; seed=$2; shift 2
  log=${name}_${seed}.log
  timeout $SIM_TIMEOUT ./simv +vcs+lic+wait +ntb_random_seed=$seed -cm $CM -cm_name ${name}_${seed} \
         +UVM_VERBOSITY=UVM_NONE "$@" > $log 2>&1
  # Las aserciones de uart_sva imprimen su ID (A-WB-01, A-TX-02, ...) con $error;
  # no son UVM_ERROR, así que se cuentan aparte. A-MDM-02 es el error conocido
  # AMB-03 (falla en cada reset) y no cuenta como falla.
  nsva=$(grep -E "A-(WB|TX|LB|MDM|INT)-[0-9]+" $log | grep -v -E "^UVM_|A-MDM-02" | wc -l)
  if grep -q "PASO LA PRUEBA" $log && [ "$nsva" = "0" ]; then res="PASA "; else res="FALLA"; fi
  printf "%-18s semilla %-4s %s sva=%-3s tx=%-5s rx=%-5s lecturas=%-6s omitidos=%-5s cov=%s\n" \
    "$name" "$seed" "$res" "$nsva" \
    "$(grep -m1 'caracteres TX comparados' $log | awk '{print $NF}')" \
    "$(grep -m1 'caracteres RX comparados' $log | awk '{print $NF}')" \
    "$(grep -m1 'lecturas comparadas' $log | awk '{print $NF}')" \
    "$(grep -m1 'omitidos por ambigüedad' $log | awk '{print $NF}')" \
    "$(grep -m1 'total   :' $log | awk '{print $3}')"
  # Solo los mensajes (UVM_ERROR archivo(línea) @ tiempo), no la línea "UVM_ERROR : 0" del resumen
  if [ "$res" = "FALLA" ]; then
    grep -E "^UVM_(ERROR|FATAL) +[^ :]|Error-" $log | head -8
    grep -E "A-(WB|TX|LB|MDM|INT)-[0-9]+" $log | grep -v -E "^UVM_|A-MDM-02" | head -4
  fi
}

# Lanza una simulación en segundo plano sin pasar de JOBS a la vez
launch() {
  while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do sleep 0.5; done
  run "$@" &
}

if [ "$MODE" = "one" ]; then
  ./simv +vcs+lic+wait +ntb_random_seed=$SEED +UVM_VERBOSITY=UVM_LOW $ARGS
  exit 0
fi

echo "=== Prueba base: $SEEDS semillas ==="
for s in $(seq 1 $SEEDS); do launch base $s; done
wait

if [ "$MODE" = "full" ]; then
  echo "=== Casos de esquina (cc_*.args) ==="
  for f in cc_*.args; do
    [ -e "$f" ] || continue
    args=$(grep -v '^#' $f | tr '\n' ' ')
    for s in $(seq 1 $CC_SEEDS); do launch ${f%.args} $s $args; done
  done
  wait
fi
echo "(simulaciones: $(( $(date +%s) - T0 )) s)"

# Resumen de resultados de todos los logs de simulación
n_total=$(ls base_*.log cc_*_*.log 2>/dev/null | wc -l)
n_pasa=$(grep -l "PASO LA PRUEBA" base_*.log cc_*_*.log 2>/dev/null | wc -l)
echo "=== Resultado: $n_pasa de $n_total simulaciones pasan ==="
echo "--- Errores conocidos del DUT (ID: ocurrencias en los logs) ---"
grep -h -o "KNOWN_BUG_AMB[0-9]*" base_*.log cc_*_*.log 2>/dev/null | sort | uniq -c
echo "--- Aserciones que fallaron (ID: ocurrencias; A-MDM-02 es AMB-03) ---"
grep -h -o -E "A-(WB|TX|LB|MDM|INT)-[0-9]+" base_*.log cc_*_*.log 2>/dev/null | sort | uniq -c

echo "=== Cobertura fusionada (URG) ==="
urg -full64 -dir simv.vdb -format both $EL -report urg_all > urg.log 2>&1
if [ ! -f urg_all/dashboard.txt ]; then
  echo "URG no generó el reporte:"; tail -20 urg.log; exit 1
fi
sed -n '/Total Coverage Summary/,/^$/p' urg_all/dashboard.txt
echo "--- Por módulo ---"
sed -n '/Total Module Definition Coverage Summary/,$p' urg_all/modlist.txt 2>/dev/null | head -30
echo "--- Grupos de cobertura funcional ---"
grep -E "uart_coverage::" urg_all/groups.txt

if [ "$HOLES" = "1" ]; then
  echo "=== Huecos de código dentro de tb_top.dut ==="
  cp urg_all/modinfo.txt dut_info.txt
  echo "--- Totales por métrica ---"
  grep -E "^(Line|Condition|Toggle|FSM|Branch)|^(TOTAL|LINE|COND|TOGGLE|BRANCH|FSM)" dut_info.txt | head -30
  echo "--- Líneas no ejecutadas ---"
  grep -E "==>" dut_info.txt | head -20
  echo "--- Condiciones, FSM y ramas no cubiertas ---"
  grep -v -E '^\s*$' dut_info.txt | grep -B5 -A1 "Not Covered" | head -80
  echo "--- Toggle no cubierto ---"
  grep -E " No " dut_info.txt | head -30
  echo "=== Bins funcionales no cubiertos ==="
  grep -A8 "Uncovered bins" urg_all/grpinfo.txt | grep -v -E "^--$|^\s*$" | head -60
fi
echo "(t = $(( $(date +%s) - T0 )) s)"
echo "Reporte HTML: urg_all/dashboard.html"