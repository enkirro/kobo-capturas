DIR="${DIR:-/mnt/onboard/.adds/subir-capturas}"
ONBOARD="${ONBOARD:-/mnt/onboard}"
RUTAS="${RUTAS:-/proc/net/route}"
LOG="$DIR/subir.log"

ejecutar_desde_ram() {
  copia="$1"
  shift
  [ "$0" = "$copia" ] && return
  cp "$0" "$copia.$$" 2>/dev/null && mv -f "$copia.$$" "$copia" && exec sh "$copia" "$@"
}

registrar() {
  echo "$(date '+%Y-%m-%d %H:%M:%S') $NOMBRE: $1" >> "$LOG"
}

avisar() {
  [ -n "$SILENCIOSO" ] && return 0
  command -v qndb >/dev/null 2>&1 || return 0
  qndb -m mwcToast "${3:-3000}" "$1" "$2" >/dev/null 2>&1
}

hay_red() {
  [ -r "$RUTAS" ] || return 0
  while read -r _ destino _; do
    [ "$destino" = 00000000 ] && return 0
  done < "$RUTAS"
  return 1
}

segundos_encendido() {
  read -r encendido _ < /proc/uptime 2>/dev/null || encendido=0
  echo "${encendido%.*}"
}

cargar_configuracion() {
  configuracion="/tmp/$NOMBRE-config.$$"
  [ -f "$DIR/config.sh" ] && tr -d '\r' < "$DIR/config.sh" > "$configuracion" && . "$configuracion"
  configuracion_leida=$?
  rm -f "$configuracion"
  aceptar_nombres_antiguos
  completar_valores_por_defecto
  return "$configuracion_leida"
}

aceptar_nombres_antiguos() {
  URL_SERVIDOR="${URL_SERVIDOR:-$URL}"
  PASSWORD_SERVIDOR="${PASSWORD_SERVIDOR:-$PASSWORD}"
  PATRON_CAPTURAS="${PATRON_CAPTURAS:-$PATRON}"
  SEGUNDOS_ESPERA_RED="${SEGUNDOS_ESPERA_RED:-$ESPERA_RED}"
  MINUTOS_SIN_CAPTURAS_PARA_DESACTIVAR="${MINUTOS_SIN_CAPTURAS_PARA_DESACTIVAR:-$INACTIVO_MIN}"
}

completar_valores_por_defecto() {
  [ -n "$PATRON_CAPTURAS" ] || PATRON_CAPTURAS='^screen.*\.png$'
  SEGUNDOS_ESPERA_RED="${SEGUNDOS_ESPERA_RED:-45}"
  MINUTOS_SIN_CAPTURAS_PARA_DESACTIVAR="${MINUTOS_SIN_CAPTURAS_PARA_DESACTIVAR:-0}"
}

nombres_de_capturas() {
  for fichero in "$ONBOARD"/*; do
    [ -f "$fichero" ] && printf '%s\n' "${fichero##*/}"
  done | grep -i -E -e "$PATRON_CAPTURAS"
}

contar_capturas() {
  NUM_CAPTURAS=$(nombres_de_capturas | grep -c '')
}
