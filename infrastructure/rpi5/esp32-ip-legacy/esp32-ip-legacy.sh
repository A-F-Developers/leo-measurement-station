#!/bin/sh
# Parche temporal (28/11/2026): el firmware del ESP32 tiene escrita la IP vieja de la RPi5
# (172.18.147.188). Mientras esa IP esté libre en la red del LIT, la RPi5 la suma como IP
# secundaria de wlan0 para que el ESP32 encuentre el broker. Si aparece otro equipo con esa
# IP, se quita y no se vuelve a intentar hasta el próximo arranque.
# Se retira cuando haya reserva DHCP o firmware con mDNS:
#   sudo systemctl disable --now esp32-ip-legacy.timer && sudo ip addr del 172.18.147.188/25 dev wlan0
IP=172.18.147.188
DEV=wlan0
PFX=25
FLAG=/run/esp32-ip-legacy.conflicto
log() { logger -t esp32-ip-legacy "$*"; echo "$*"; }

if ip -4 addr show dev "$DEV" | grep -q " $IP/"; then
  # Ya la tenemos: arping -D devuelve 0 si nadie más responde por esa IP.
  if ! arping -D -q -c 3 -w 4 -I "$DEV" "$IP"; then
    ip addr del "$IP/$PFX" dev "$DEV"
    touch "$FLAG"
    log "CONFLICTO: otro equipo usa $IP; se quitó de $DEV (no se reintenta hasta reiniciar)"
  fi
else
  [ -e "$FLAG" ] && exit 0
  if ! ip -4 addr show dev "$DEV" | grep -q "inet "; then
    exit 0   # wlan0 sin IP (WiFi caído): no hacer nada
  fi
  if arping -D -q -c 3 -w 4 -I "$DEV" "$IP"; then
    ip addr add "$IP/$PFX" dev "$DEV" noprefixroute
    log "agregada $IP como IP secundaria de $DEV"
  else
    log "$IP ocupada por otro equipo; no se agrega"
  fi
fi
