#!/bin/sh

NOMBRE=subir
. "${DIR:-/mnt/onboard/.adds/subir-capturas}/comun.sh"

COPIA_EN_RAM=/tmp/subir-capturas.sh
CANDADO=/tmp/subir-capturas.lock
SEGUNDOS_MINIMOS_DESDE_CAPTURA=3
MODO="${1:-normal}"
[ "$MODO" = auto ] && SILENCIOSO=1

main() {
  ejecutar_desde_ram "$COPIA_EN_RAM" "$@"
  cd / || exit 1
  [ "$MODO" = auto ] && ! hay_red && exit 0
  esperar_turno
  recortar_log
  preparar_configuracion
  elegir_metodo_de_subida
  listar_capturas
  [ -n "$CAPTURAS" ] || terminar_sin_capturas
  anunciar_subida
  esperar_servidor
  subir_capturas
  informar_resultado
  reescanear_biblioteca_si_hace_falta
}

esperar_turno() {
  intentos=0
  until mkdir "$CANDADO" 2>/dev/null; do
    liberar_candado_huerfano && continue
    intentos=$((intentos + 1))
    [ "$intentos" -lt 60 ] || exit 0
    sleep 1
  done
  echo $$ > "$CANDADO/pid"
  trap 'rm -rf "$CANDADO"' EXIT
}

liberar_candado_huerfano() {
  pid=$(cat "$CANDADO/pid" 2>/dev/null)
  [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null && rm -rf "$CANDADO"
}

recortar_log() {
  [ -f "$LOG" ] && [ "$(wc -c < "$LOG")" -gt 102400 ] || return 0
  tail -n 200 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
}

preparar_configuracion() {
  cargar_configuracion || salir_con_error "Falta config.sh"
  [ -n "$URL_SERVIDOR" ] && [ -n "$PASSWORD_SERVIDOR" ] ||
    salir_con_error "Revisa URL_SERVIDOR y PASSWORD_SERVIDOR en config.sh"
  [ "$MODO" = auto ] && SEGUNDOS_ESPERA_RED=0
  descomponer_url "${URL_SERVIDOR%/}/"
}

descomponer_url() {
  URL="$1"
  URL_SIN_ESQUEMA=${URL#http://}
  HOST_PUERTO=${URL_SIN_ESQUEMA%%/*}
  RUTA="/${URL_SIN_ESQUEMA#*/}"
  HOST=${HOST_PUERTO%:*}
  PUERTO=${HOST_PUERTO##*:}
  [ "$PUERTO" = "$HOST_PUERTO" ] && PUERTO=80
}

elegir_metodo_de_subida() {
  if [ -x "$DIR/curl" ]; then
    METODO=curl CURL="$DIR/curl"
  elif command -v curl >/dev/null 2>&1; then
    METODO=curl CURL=curl
  elif command -v nc >/dev/null 2>&1 && url_es_http; then
    METODO=nc
  elif wget_permite_subir; then
    METODO=wget
  else
    registrar_herramientas_disponibles
    salir_con_error "Sin herramienta de subida (ver subir.log)"
  fi
}

url_es_http() {
  [ "$URL_SIN_ESQUEMA" != "$URL" ]
}

wget_permite_subir() {
  wget --help 2>&1 | grep -q -- '--post-file'
}

registrar_herramientas_disponibles() {
  registrar "$( (busybox 2>&1 | head -n 1) 2>/dev/null)"
  for herramienta in curl nc wget; do
    registrar "$herramienta: $(command -v $herramienta || echo no)"
  done
}

listar_capturas() {
  read -r segundos_encendido _ < /proc/uptime 2>/dev/null || segundos_encendido=0
  ARRANQUE=$(( $(date +%s) - ${segundos_encendido%.*} ))
  clasificar_capturas
  [ "$RECIENTES" -gt 0 ] && [ "$MODO" != auto ] || return 0
  sleep "$SEGUNDOS_MINIMOS_DESDE_CAPTURA"
  clasificar_capturas
}

clasificar_capturas() {
  ahora=$(date +%s)
  CAPTURAS="" ANTERIORES_AL_ARRANQUE="" RECIENTES=0
  for captura in $(ls -1 "$ONBOARD" 2>/dev/null | grep -i -E "$PATRON_CAPTURAS"); do
    modificada=$(date -r "$ONBOARD/$captura" +%s 2>/dev/null || echo 0)
    if [ $((ahora - modificada)) -lt "$SEGUNDOS_MINIMOS_DESDE_CAPTURA" ]; then
      RECIENTES=$((RECIENTES + 1))
      continue
    fi
    CAPTURAS="$CAPTURAS $captura"
    [ "$modificada" -lt "$ARRANQUE" ] && ANTERIORES_AL_ARRANQUE="$ANTERIORES_AL_ARRANQUE $captura"
  done
}

terminar_sin_capturas() {
  [ "$MODO" = normal ] && informar "No hay capturas" "Nada que subir"
  exit 0
}

anunciar_subida() {
  set -- $CAPTURAS
  TOTAL=$#
  avisar "Subiendo capturas" "$TOTAL en cola"
  registrar "subida ($MODO) con $METODO: $TOTAL captura(s)"
}

esperar_servidor() {
  inicio=$(date +%s)
  until servidor_disponible; do
    [ $(( $(date +%s) - inicio )) -lt "$SEGUNDOS_ESPERA_RED" ] || abandonar_por_servidor_no_disponible
    sleep 2
  done
}

abandonar_por_servidor_no_disponible() {
  [ "$MODO" = auto ] && registrar "el servidor no responde, se subirán más tarde" && exit 1
  salir_con_error "No conecta con el servidor"
}

servidor_disponible() {
  case "$METODO" in
    curl) "$CURL" -fsI --max-time 5 -H "pw: $PASSWORD_SERVIDOR" -o /dev/null "$URL" ;;
    nc) es_exito_http "$(consultar_con_nc)" ;;
    wget) wget -q -T 5 --header="pw: $PASSWORD_SERVIDOR" -O /dev/null "$URL" ;;
  esac
}

subir_capturas() {
  for captura in $CAPTURAS; do
    subir_y_borrar "$captura"
  done
}

subir_y_borrar() {
  fecha=$(date -r "$ONBOARD/$1" +%Y%m%d-%H%M%S 2>/dev/null || date +%Y%m%d-%H%M%S)
  if subir_fichero "$ONBOARD/$1" "kobo_${fecha}_$1"; then
    rm -f "$ONBOARD/$1" && registrar "OK  $1"
  else
    registrar "ERR $1"
  fi
}

subir_fichero() {
  case "$METODO" in
    curl) "$CURL" -fsS --max-time 120 -H "pw: $PASSWORD_SERVIDOR" -o /dev/null -T "$1" "$URL$2" 2>> "$LOG" ;;
    nc) subir_con_nc "$1" "$2" ;;
    wget) wget -q -T 120 --header="pw: $PASSWORD_SERVIDOR" --post-file="$1" -O /dev/null "$URL$2?raw" 2>> "$LOG" ;;
  esac
}

subir_con_nc() {
  respuesta=$(enviar_con_nc "$1" "$RUTA$2")
  es_exito_http "$respuesta" && return 0
  registrar "respuesta: ${respuesta:-(nada)}"
  return 1
}

consultar_con_nc() {
  printf 'HEAD %s HTTP/1.1\r\nHost: %s\r\nPW: %s\r\nConnection: close\r\n\r\n' \
    "$RUTA" "$HOST_PUERTO" "$PASSWORD_SERVIDOR" |
    nc -w 5 "$HOST" "$PUERTO" 2>/dev/null | primera_linea
}

enviar_con_nc() {
  {
    printf 'PUT %s HTTP/1.1\r\nHost: %s\r\nPW: %s\r\nContent-Length: %s\r\nConnection: close\r\n\r\n' \
      "$2" "$HOST_PUERTO" "$PASSWORD_SERVIDOR" "$(wc -c < "$1" | tr -d ' ')"
    cat "$1"
  } | nc -w 20 "$HOST" "$PUERTO" 2>> "$LOG" | primera_linea
}

primera_linea() {
  head -n 1 | tr -d '\r'
}

es_exito_http() {
  case "$1" in
    "HTTP/1."?" 20"[01]*) return 0 ;;
  esac
  return 1
}

informar_resultado() {
  PENDIENTES=0
  for captura in $CAPTURAS; do
    [ -e "$ONBOARD/$captura" ] && PENDIENTES=$((PENDIENTES + 1))
  done
  SUBIDAS=$((TOTAL - PENDIENTES))
  if [ "$PENDIENTES" -eq 0 ]; then
    informar "Capturas enviadas" "$SUBIDAS subida(s) y borrada(s) del Kobo"
  else
    informar "Error al subir" "$PENDIENTES fallida(s), ver subir.log"
  fi
}

reescanear_biblioteca_si_hace_falta() {
  hace_falta_reescanear && command -v qndb >/dev/null 2>&1 && qndb -m pfmRescanBooks >/dev/null 2>&1
}

hace_falta_reescanear() {
  [ "$SUBIDAS" -gt 0 ] || return 1
  [ "$MODO" != auto ] && return 0
  for captura in $ANTERIORES_AL_ARRANQUE; do
    [ -e "$ONBOARD/$captura" ] || return 0
  done
  return 1
}

informar() {
  registrar "$1 - $2"
  avisar "$1" "$2"
}

salir_con_error() {
  informar "Error al subir" "$1"
  exit 1
}

main "$@"
