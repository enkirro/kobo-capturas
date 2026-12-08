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

cargar_configuracion() {
  PATRON_CAPTURAS='^screen.*\.png$'
  SEGUNDOS_ESPERA_RED=45
  MINUTOS_SIN_CAPTURAS_PARA_DESACTIVAR=0
  [ -f "$DIR/config.sh" ] || return 1
  tr -d '\r' < "$DIR/config.sh" > "/tmp/$NOMBRE-config.sh" && . "/tmp/$NOMBRE-config.sh"
  rm -f "/tmp/$NOMBRE-config.sh"
}
