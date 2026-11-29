# Parche temporal: IP secundaria de la RPi5 para el ESP32

> **Estado:** instalado a mano en la RPi5 del LIT el 28/11/2026. Es **temporal**: se retira
> cuando el ESP32 deje de depender de la IP de la RPi5 (ver «Cuándo sacarlo»).

## Problema

El firmware del ESP32 (`tesis-sensor-node`) tiene escrita la IP del broker: `172.18.147.188`,
la que tenía la RPi5 cuando se grabó el ~20/11. La RPi5 recibe su IP por el DHCP del LIT, que se
la cambió dos veces en noviembre (`.143` → `.188` → `.167`). Cada cambio deja al ESP32
publicando a una dirección donde no hay nadie, y el BME280 deja de guardar datos sin ninguna
alerta: pasó del 25/11 18:07 al 28/11 14:02 UTC.

En la consola serie del ESP32 (`/dev/ttyUSB0`, 115200 baudios; está enchufado por USB a la
RPi5) se ve así:

```
[MQTT] Conectando a 172.18.147.188:1883...
[MQTT] Conexión fallida. Error=-3, retorno=0
```

## Qué hace

En vez de regrabar el firmware, la RPi5 se suma la IP vieja como **IP secundaria** de `wlan0`,
sin tocar la que le da el DHCP. El broker escucha en `0.0.0.0:1883`, así que el ESP32 se
reconecta solo.

`esp32-ip-legacy.timer` ejecuta `esp32-ip-legacy.sh` al minuto de arrancar y después cada 2 minutos:

| Estado | Acción |
|---|---|
| La RPi5 tiene la `.188` y nadie más responde por ella (`arping -D`) | nada |
| La RPi5 tiene la `.188` y **otro equipo** responde por ella | la quita y marca el conflicto: no la vuelve a pedir hasta reiniciar |
| La RPi5 no la tiene (reinicio o reconexión del WiFi) y está libre | la agrega (`noprefixroute`, la ruta sigue saliendo por la IP del DHCP) |
| `wlan0` sin IP, o conflicto marcado | nada |

El riesgo que cubre la detección de duplicados es que el DHCP del LIT le entregue la `.188` a
otro equipo: en ese caso la RPi5 la suelta y el ESP32 vuelve a quedar sin broker, pero no se
le corta la red a nadie.

## Instalar

En la RPi5, desde esta carpeta:

```bash
sudo install -m 755 esp32-ip-legacy.sh /usr/local/bin/
sudo install -m 644 esp32-ip-legacy.service esp32-ip-legacy.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now esp32-ip-legacy.timer
```

Requiere `arping` de iputils (viene en Raspberry Pi OS).

## Verificar

```bash
ip -4 addr show wlan0                     # tiene que aparecer 172.18.147.188 ... secondary
journalctl -t esp32-ip-legacy -n 10       # agregados, conflictos
systemctl list-timers esp32-ip-legacy.timer
docker compose exec meteo_db psql -U meteo_app -d meteo_data -tAc \
  "SELECT MAX(time) FROM env_metrics WHERE producer = 'bme280'"   # último dato del sensor
```

## Cuándo sacarlo

Cuando se dé cualquiera de estas dos soluciones de fondo:

- una **reserva DHCP** en el LIT para la MAC de la RPi5 (`2c:cf:67:f0:e5:2d`), con el firmware
  apuntando a esa IP fija; o
- un firmware que resuelva el broker **por nombre** (`raspberrypi.local`, mDNS).

```bash
sudo systemctl disable --now esp32-ip-legacy.timer
sudo ip addr del 172.18.147.188/25 dev wlan0
sudo rm /usr/local/bin/esp32-ip-legacy.sh /etc/systemd/system/esp32-ip-legacy.{service,timer}
sudo systemctl daemon-reload
```
