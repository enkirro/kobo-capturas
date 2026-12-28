#!/bin/sh

NOMBRE=subir
. "${DIR:-/mnt/onboard/.adds/subir-capturas}/comun.sh"

COPIA_EN_RAM=/tmp/subir-capturas.sh
CANDADO=/tmp/subir-capturas.lock
SEGUNDOS_MINIMOS_DESDE_CAPTURA=3
SEGUNDOS_MAXIMOS_POR_CONSULTA=10
SEGUNDOS_MAXIMOS_POR_SUBIDA=60
SEGUNDOS_MAXIMOS_DE_TURNO=90
SALTO_DE_LINEA='
'
MODO="${1:-normal}"
[ "$MODO" = auto ] && SILENCIOSO=1

main() {
  ejecutar_desde_ram "$COPIA_EN_RAM" "$@"
  cd / || exit 1
  [ "$MODO" = auto ] && ! hay_red && exit 0
  [ "$MODO" = normal ] && reanudar_vigilancia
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

reanudar_vigilancia() {
  sh "$DIR/vigilar.sh" reanudar < /dev/null > /dev/null 2>&1 &
}

esperar_turno() {
  intentos=0
  until mkdir "$CANDADO" 2>/dev/null; do
    liberar_candado_huerfano && continue
    intentos=$((intentos + 1))
    [ "$intentos" -eq 3 ] && avisar "Subida en marcha" "Esperando a que termine"
    [ "$intentos" -lt "$SEGUNDOS_MAXIMOS_DE_TURNO" ] || salir_con_error "Otra subida sigue en marcha"
    sleep 1
  done
  echo $$ > "$CANDADO/pid"
  trap 'rm -rf "$CANDADO"' EXIT
}

liberar_candado_huerfano() {
  candado_huerfano && rm -rf "$CANDADO"
}

candado_huerfano() {
  pid=$(cat "$CANDADO/pid" 2>/dev/null)
  if [ -n "$pid" ]; then
    ! kill -0 "$pid" 2>/dev/null
  else
    [ "$intentos" -ge 5 ]
  fi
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
  else
    registrar_herramientas_disponibles
    salir_con_error "Sin herramienta de subida (ver subir.log)"
  fi
}

url_es_http() {
  [ "$URL_SIN_ESQUEMA" != "$URL" ]
}

registrar_herramientas_disponibles() {
  registrar "$( (busybox 2>&1 | head -n 1) 2>/dev/null)"
  for herramienta in curl nc; do
    registrar "$herramienta: $(command -v $herramienta || echo no)"
  done
}

listar_capturas() {
  ARRANQUE=$(( $(date +%s) - $(segundos_encendido) ))
  clasificar_capturas
  [ "$RECIENTES" -gt 0 ] && [ "$MODO" != auto ] || return 0
  sleep "$SEGUNDOS_MINIMOS_DESDE_CAPTURA"
  clasificar_capturas
}

clasificar_capturas() {
  ahora=$(date +%s)
  CAPTURAS="" TOTAL=0 RECIENTES=0
  while IFS= read -r captura; do
    [ -n "$captura" ] || continue
    if captura_reciente "$captura"; then
      RECIENTES=$((RECIENTES + 1))
    else
      CAPTURAS="$CAPTURAS$captura$SALTO_DE_LINEA"
      TOTAL=$((TOTAL + 1))
    fi
  done <<FIN
$(nombres_de_capturas)
FIN
}

captura_reciente() {
  edad=$((ahora - $(fecha_de_captura "$1")))
  [ "$edad" -ge 0 ] && [ "$edad" -lt "$SEGUNDOS_MINIMOS_DESDE_CAPTURA" ]
}

fecha_de_captura() {
  date -r "$ONBOARD/$1" +%s 2>/dev/null || echo 0
}

terminar_sin_capturas() {
  [ "$MODO" = normal ] && informar "No hay capturas" "Nada que subir"
  exit 0
}

anunciar_subida() {
  avisar "Subiendo capturas" "$TOTAL en cola"
  registrar "subida ($MODO) con $METODO: $TOTAL captura(s)"
}

esperar_servidor() {
  inicio=$(segundos_encendido)
  until servidor_disponible; do
    abandonar_si_el_servidor_rechaza
    [ $(( $(segundos_encendido) - inicio )) -lt "$SEGUNDOS_ESPERA_RED" ] || abandonar_por_servidor_no_disponible
    sleep 2
  done
}

abandonar_si_el_servidor_rechaza() {
  case "$CODIGO_SERVIDOR" in
    401) salir_con_error "Contraseña incorrecta (401)" ;;
    403) salir_con_error "Sin permiso: revisa URL y contraseña (403)" ;;
    404) salir_con_error "La carpeta no existe: revisa la URL (404)" ;;
  esac
}

abandonar_por_servidor_no_disponible() {
  [ -n "$CODIGO_SERVIDOR" ] && salir_con_error "El servidor responde con error $CODIGO_SERVIDOR"
  [ "$MODO" = auto ] && registrar "el servidor no responde, se subirán más tarde" && exit 1
  salir_con_error "No conecta con el servidor"
}

servidor_disponible() {
  CODIGO_SERVIDOR=$(codigo_http "$(consultar_servidor)")
  es_codigo_de_exito "$CODIGO_SERVIDOR"
}

consultar_servidor() {
  case "$METODO" in
    curl) "$CURL" -sI --max-time 5 -H "pw: $PASSWORD_SERVIDOR" "$URL" 2>/dev/null | primera_linea ;;
    nc) consultar_con_nc ;;
  esac
}

codigo_http() {
  case "$1" in
    *HTTP/[0-9]*" "[1-5][0-9][0-9]*) ;;
    *) return ;;
  esac
  codigo=${1#*HTTP/[0-9]* }
  echo "${codigo%%[!0-9]*}"
}

es_codigo_de_exito() {
  [ "$1" = 200 ] || [ "$1" = 201 ]
}

subir_capturas() {
  SUBIDAS=0 SUBIDA_ALGUNA_ANTERIOR_AL_ARRANQUE=""
  while IFS= read -r captura; do
    [ -n "$captura" ] || continue
    subir_y_borrar "$captura" || [ -n "$CODIGO_SUBIDA" ] || break
  done <<FIN
$CAPTURAS
FIN
}

subir_y_borrar() {
  modificada=$(fecha_de_captura "$1")
  if ! subir_fichero "$ONBOARD/$1" "$(nombre_en_servidor "$1")"; then
    registrar "ERR $1"
    return 1
  fi
  if ! rm -f "$ONBOARD/$1"; then
    registrar "ERR $1: subida, pero no se ha podido borrar"
    return 1
  fi
  registrar "OK  $1"
  SUBIDAS=$((SUBIDAS + 1))
  [ "$modificada" -ge "$ARRANQUE" ] || SUBIDA_ALGUNA_ANTERIOR_AL_ARRANQUE=1
}

nombre_en_servidor() {
  fecha=$(date -r "$ONBOARD/$1" +%Y%m%d-%H%M%S 2>/dev/null || date +%Y%m%d-%H%M%S)
  printf 'kobo_%s_%s' "$fecha" "$1" | tr -c 'A-Za-z0-9._-' '_'
}

subir_fichero() {
  respuesta=$(enviar_fichero "$1" "$2")
  CODIGO_SUBIDA=$(codigo_http "$respuesta")
  es_codigo_de_exito "$CODIGO_SUBIDA" && return 0
  registrar "respuesta: ${respuesta:-(nada)}"
  return 1
}

enviar_fichero() {
  case "$METODO" in
    curl) enviar_con_curl "$1" "$URL$2" ;;
    nc) enviar_con_nc "$1" "$RUTA$2" ;;
  esac
}

enviar_con_curl() {
  "$CURL" -g -sS --max-time "$SEGUNDOS_MAXIMOS_POR_SUBIDA" -H "pw: $PASSWORD_SERVIDOR" \
    -o /dev/null -w 'HTTP/1.1 %{http_code}' -T "$1" "$2" 2>> "$LOG"
}

consultar_con_nc() {
  printf 'HEAD %s HTTP/1.1\r\nHost: %s\r\nPW: %s\r\nConnection: close\r\n\r\n' \
    "$RUTA" "$HOST_PUERTO" "$PASSWORD_SERVIDOR" |
    con_limite "$SEGUNDOS_MAXIMOS_POR_CONSULTA" nc -w 5 "$HOST" "$PUERTO" 2>/dev/null | primera_linea
}

enviar_con_nc() {
  {
    printf 'PUT %s HTTP/1.1\r\nHost: %s\r\nPW: %s\r\nContent-Length: %s\r\nConnection: close\r\n\r\n' \
      "$2" "$HOST_PUERTO" "$PASSWORD_SERVIDOR" "$(wc -c < "$1" | tr -d ' ')"
    cat "$1"
  } | con_limite "$SEGUNDOS_MAXIMOS_POR_SUBIDA" nc -w 20 "$HOST" "$PUERTO" 2>> "$LOG" | primera_linea
}

con_limite() {
  limite="$1"
  shift
  { "$@" <&3 3<&- & } 3<&0
  pid_limitado=$!
  matar_tras "$limite" "$pid_limitado" < /dev/null > /dev/null 2>&1 &
  pid_cronometro=$!
  wait "$pid_limitado"
  resultado=$?
  kill "$pid_cronometro" 2>/dev/null
  return "$resultado"
}

matar_tras() {
  segundos=0
  while [ "$segundos" -lt "$1" ]; do
    sleep 1
    segundos=$((segundos + 1))
  done
  kill "$2"
}

primera_linea() {
  head -n 1 | tr -d '\r'
}

informar_resultado() {
  PENDIENTES=$((TOTAL - SUBIDAS))
  if [ "$PENDIENTES" -eq 0 ]; then
    informar "Capturas enviadas" "$SUBIDAS subida(s) y borrada(s) del Kobo"
  else
    informar "Error al subir" "$PENDIENTES pendiente(s), ver subir.log"
  fi
}

reescanear_biblioteca_si_hace_falta() {
  hace_falta_reescanear && command -v qndb >/dev/null 2>&1 && qndb -m pfmRescanBooks >/dev/null 2>&1
}

hace_falta_reescanear() {
  [ "$SUBIDAS" -gt 0 ] || return 1
  [ "$MODO" != auto ] || [ -n "$SUBIDA_ALGUNA_ANTERIOR_AL_ARRANQUE" ]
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
