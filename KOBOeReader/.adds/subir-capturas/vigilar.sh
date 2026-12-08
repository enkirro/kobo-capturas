#!/bin/sh

NOMBRE=vigilar
. "${DIR:-/mnt/onboard/.adds/subir-capturas}/comun.sh"

NM_DIR="${NM_DIR:-$ONBOARD/.adds/nm}"
COPIA_EN_RAM=/tmp/vigilar-capturas.sh
FICHERO_PID_PRINCIPAL=/tmp/vigilar-capturas.pid
FICHERO_PID_VIGILANTE=/tmp/vigilar-capturas.vigilante
FICHERO_ULTIMA_CAPTURA=/tmp/vigilar-capturas.ultima
LANZADOR_INOTIFYD=/tmp/vigilar-capturas-evento.sh
ESTADO="$DIR/estado"
MENU="$NM_DIR/capturas-modo"

main() {
  ejecutar_desde_ram "$COPIA_EN_RAM" "$@"
  cd / || exit 1
  case "$1" in
    toggle) alternar_modo_captura ;;
    start) activar_modo_captura ;;
    stop) desactivar_modo_captura_con_aviso ;;
    apagar) desactivar_modo_captura_si_esta_activo ;;
    w) avisar_si_es_captura "$3" ;;
    *) echo "uso: $0 toggle|start|stop|apagar" && exit 1 ;;
  esac
}

alternar_modo_captura() {
  if modo_captura_activo; then
    desactivar_modo_captura_con_aviso
  else
    activar_modo_captura
  fi
}

modo_captura_activo() {
  [ "$(cat "$ESTADO" 2>/dev/null)" = on ]
}

activar_modo_captura() {
  detener_procesos_anteriores
  exigir_nickeldbus
  cargar_configuracion
  echo $$ > "$FICHERO_PID_PRINCIPAL"
  date +%s > "$FICHERO_ULTIMA_CAPTURA"
  qndb -m nsScreenshots enable >/dev/null 2>&1
  guardar_estado on
  lanzar_vigilante
  registrar "activado (modo $MODO_VIGILANCIA)"
  trap terminar TERM INT
  avisar "Capturas activadas" "Pulsa el botón de encendido"
  supervisar_vigilante
}

exigir_nickeldbus() {
  command -v qndb >/dev/null 2>&1 && return
  registrar "falta NickelDBus, no se puede activar"
  exit 1
}

supervisar_vigilante() {
  while true; do
    esperar_al_vigilante
    desactivar_si_lleva_tiempo_sin_capturas
    relanzar_vigilante_si_ha_terminado
  done
}

esperar_al_vigilante() {
  if desactivacion_automatica_habilitada; then
    dormir 60
  else
    wait "$PID_VIGILANTE"
  fi
}

desactivacion_automatica_habilitada() {
  [ "$MINUTOS_SIN_CAPTURAS_PARA_DESACTIVAR" -gt 0 ]
}

desactivar_si_lleva_tiempo_sin_capturas() {
  desactivacion_automatica_habilitada || return
  ultima=$(cat "$FICHERO_ULTIMA_CAPTURA" 2>/dev/null || echo 0)
  [ $(( $(date +%s) - ultima )) -ge $((MINUTOS_SIN_CAPTURAS_PARA_DESACTIVAR * 60)) ] || return
  desactivar_funcion_de_captura
  avisar "Capturas desactivadas" "Tras $MINUTOS_SIN_CAPTURAS_PARA_DESACTIVAR min sin usarlas" 4000
  registrar "desactivado por inactividad"
  terminar
}

relanzar_vigilante_si_ha_terminado() {
  kill -0 "$PID_VIGILANTE" 2>/dev/null && return
  inotifyd_fallo_al_arrancar && FORZAR_SONDEO=1
  until memoria_montada; do dormir 5; done
  modo_captura_activo || terminar
  lanzar_vigilante
  registrar "vigilante relanzado (modo $MODO_VIGILANCIA)"
}

inotifyd_fallo_al_arrancar() {
  memoria_montada && [ $(( $(date +%s) - VIGILANTE_LANZADO_EN )) -lt 10 ]
}

memoria_montada() {
  [ -d "$ONBOARD/.kobo" ]
}

dormir() {
  sleep "$1" &
  PID_SLEEP=$!
  wait "$PID_SLEEP"
  PID_SLEEP=""
}

terminar() {
  kill "$PID_VIGILANTE" $PID_SLEEP 2>/dev/null
  borrar_si_contiene "$FICHERO_PID_VIGILANTE" "$PID_VIGILANTE"
  borrar_si_contiene "$FICHERO_PID_PRINCIPAL" "$$"
  exit 0
}

borrar_si_contiene() {
  [ "$(cat "$1" 2>/dev/null)" = "$2" ] && rm -f "$1"
}

lanzar_vigilante() {
  if usar_inotifyd; then
    lanzar_inotifyd
  else
    lanzar_sondeo
  fi
  PID_VIGILANTE=$!
  VIGILANTE_LANZADO_EN=$(date +%s)
  echo "$PID_VIGILANTE" > "$FICHERO_PID_VIGILANTE"
}

usar_inotifyd() {
  [ -z "$FORZAR_SONDEO" ] && command -v inotifyd >/dev/null 2>&1
}

lanzar_inotifyd() {
  printf '#!/bin/sh\nexec sh "%s" "$@"\n' "$COPIA_EN_RAM" > "$LANZADOR_INOTIFYD"
  chmod +x "$LANZADOR_INOTIFYD"
  inotifyd "$LANZADOR_INOTIFYD" "$ONBOARD":w &
  MODO_VIGILANCIA=inotifyd
}

lanzar_sondeo() {
  sondear_capturas &
  MODO_VIGILANCIA=sondeo
}

sondear_capturas() {
  recuento_anterior=""
  while true; do
    sleep 1
    if memoria_montada; then
      contar_pngs
      [ -n "$recuento_anterior" ] && [ "$PNGS" -gt "$recuento_anterior" ] && avisar_captura
      recuento_anterior=$PNGS
    else
      recuento_anterior=""
    fi
  done
}

contar_pngs() {
  PNGS=0
  for fichero in "$ONBOARD"/*.png "$ONBOARD"/*.PNG; do
    [ -e "$fichero" ] && PNGS=$((PNGS + 1))
  done
}

avisar_si_es_captura() {
  case "$1" in
    *.png | *.PNG) avisar_captura ;;
  esac
}

avisar_captura() {
  contar_pngs
  avisar "Captura guardada" "$PNGS en el Kobo" 1500
  date +%s > "$FICHERO_ULTIMA_CAPTURA"
  hay_red && subir_en_segundo_plano
}

subir_en_segundo_plano() {
  (sleep 4; exec sh "$DIR/subir.sh" auto) >/dev/null 2>&1 &
}

desactivar_modo_captura_con_aviso() {
  desactivar_modo_captura
  contar_pngs
  avisar "Capturas desactivadas" "$(describir_pendientes)"
  registrar "desactivado"
}

describir_pendientes() {
  if [ "$PNGS" -gt 0 ]; then
    echo "$PNGS pendiente(s) de subir"
  else
    echo "Nada pendiente de subir"
  fi
}

desactivar_modo_captura_si_esta_activo() {
  modo_captura_activo || return 0
  desactivar_modo_captura
  registrar "desactivado al apagar o reiniciar"
}

desactivar_modo_captura() {
  detener_procesos_anteriores
  desactivar_funcion_de_captura
}

desactivar_funcion_de_captura() {
  qndb -m nsScreenshots disable >/dev/null 2>&1
  guardar_estado off
}

detener_procesos_anteriores() {
  for fichero_pid in "$FICHERO_PID_PRINCIPAL" "$FICHERO_PID_VIGILANTE"; do
    detener_si_es_nuestro "$(cat "$fichero_pid" 2>/dev/null)"
    rm -f "$fichero_pid"
  done
}

detener_si_es_nuestro() {
  [ -n "$1" ] && grep -q vigilar "/proc/$1/cmdline" 2>/dev/null && kill "$1"
}

guardar_estado() {
  echo "$1" > "$ESTADO"
  generar_menu "$1" > "$DIR/.menu.tmp" && mv -f "$DIR/.menu.tmp" "$MENU"
}

generar_menu() {
  for ubicacion in main reader; do
    if [ "$1" = on ]; then
      opcion_desactivar "$ubicacion"
    else
      opcion_activar "$ubicacion"
    fi
  done
}

opcion_activar() {
  echo "menu_item :$1 :Activar capturas :cmd_spawn :quiet:exec sh $DIR/vigilar.sh toggle"
}

opcion_desactivar() {
  echo "menu_item :$1 :Desactivar capturas :cmd_spawn :quiet:exec sh $DIR/vigilar.sh toggle"
  echo "  chain_success :nickel_wifi :enable"
  echo "  chain_success :nickel_wifi :autoconnect_silent"
  echo "  chain_success :cmd_spawn :quiet:exec sh $DIR/subir.sh fin"
}

main "$@"
