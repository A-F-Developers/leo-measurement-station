# Despliegue en la RPi5 del LIT

Reemplaza la pila que hoy corre desde `~/starlink-measurement-station` (solo Starlink) por la
pila integrada de este repo (Starlink + meteorología, ADR-003), **conservando los datos**
medidos desde agosto. Sustituye al runbook `E2E_RPI5.md` de `starlink-station-stack`, que
levantaba las dos pilas por separado.

```
antena ──gRPC──▶ acquisition ──▶ broker ──▶ starlink_consumer ──▶ starlink_health ─┐
ESP32 / OHMC ──────────────────▶ broker ──▶ meteo_consumer ────▶ meteo_data ───────┼─▶ Grafana
                                    └──bridge──▶ broker de la VM (ADR-002)          └─▶ API REST
```

**Corte de mediciones:** entre el paso 3 y el paso 5 la estación no mide (unos 5–10 minutos,
según el tamaño de la base). Hacerlo con alguien en el LIT o con el túnel SSH funcionando.

## 0. Requisitos

- Acceso SSH a la RPi5 (`ssh leonode@raspberrypi.local` en el LIT, o por el túnel de la VM).
- Acceso de lectura a este repo y a los dos submódulos desde la RPi5. El submódulo meteo usa
  SSH (`git@github.com:...`): la RPi5 necesita una clave con acceso, o cambiar la URL a HTTPS
  con `git config submodule.components/meteo.url https://github.com/BlastNeos/tesis-sensor-node.git`.
- Credenciales del OHMC si se quiere el perfil `real` completo (`api_omixom`).

## 1. Clonar y configurar

```bash
cd ~
git clone --recurse-submodules git@github.com:A-F-Developers/leo-measurement-station.git
cd leo-measurement-station
cp .env.example .env
```

Copiar desde `~/starlink-measurement-station/.env` los valores que ya están en uso, **sin
cambiarlos** (las contraseñas de las bases quedaron grabadas en los volúmenes):
`STARLINK_DB_PASSWORD`, `STATION_CONFIG_DB_PASSWORD`, `BACKEND_API_KEY`,
`GRAFANA_ADMIN_PASSWORD` y `STARLINK_NODE_ID` (en este repo se llama `NODE_ID`). Completar
`OHMC_API_TOKEN` con el token del panel del OHMC (o, si no hay token, `OHMC_EMAIL` y
`OHMC_PASSWORD`).

Copiar el bridge hacia la VM (no se versiona):

```bash
cp ~/starlink-measurement-station/services/broker/conf.d/bridge.conf infrastructure/mosquitto/conf.d/
```

Construir las imágenes antes del corte, para que la parada dure lo menos posible:

```bash
docker compose --profile real build
```

## 2. Contar filas (evidencia de que no se pierde nada)

```bash
docker exec starlink-health-db psql -U starlink_app -d starlink_health -tAc \
  "SELECT COUNT(*), MAX(time) FROM network_metrics"
```

## 3. Bajar la pila vieja (sin `-v`: los volúmenes se conservan)

```bash
cd ~/starlink-measurement-station
docker compose --profile real --profile mocks down
```

## 4. Copiar los volúmenes al proyecto nuevo

Docker nombra los volúmenes con el prefijo de la carpeta del proyecto. Se copian (no se
mueven): los volúmenes viejos quedan como respaldo hasta confirmar que todo anda.

```bash
for v in starlink_db_data station_config_db_data grafana_data mosquitto_data; do
  docker volume create leo-measurement-station_$v
  docker run --rm \
    -v starlink-measurement-station_$v:/from:ro \
    -v leo-measurement-station_$v:/to \
    alpine sh -c 'cp -a /from/. /to/'
done
```

## 5. Levantar la pila integrada

```bash
cd ~/leo-measurement-station
docker compose --profile real up -d
docker compose ps
```

Si el ESP32 todavía no mide, se pueden sumar los simuladores meteorológicos sin afectar la
telemetría real: `docker compose up -d mock_bme280` (publica con `source=mock`). No usar el
perfil `mocks` completo en la RPi5: levantaría también `mock_starlink`, que publica en el mismo
tópico que la antena.

## 6. Verificar

```bash
# 6.1 Las filas de antes siguen ahí y entran nuevas
docker exec starlink-health-db psql -U starlink_app -d starlink_health -tAc \
  "SELECT COUNT(*), MAX(time) FROM network_metrics"

# 6.2 Llegan mensajes meteorológicos y se guardan
docker compose exec broker mosquitto_sub -h localhost -t 'meteo/#' -v -C 3
docker compose exec meteo_db psql -U meteo_app -d meteo_data -c \
  "SELECT source, producer, COUNT(*), MAX(time) FROM env_metrics GROUP BY 1,2"

# 6.3 La API ve las dos bases
curl -s localhost:8000/api/v1/health | python3 -m json.tool

# 6.4 El bridge sigue replicando hacia la VM
docker compose logs broker | grep -i bridge | tail -5
```

En Grafana (`http://raspberrypi.local:3000`) tienen que aparecer las carpetas Starlink y
Meteorología, y el tablero "Correlación Red-Clima" con las dos series.

### Criterio de éxito

- [ ] 6.1: el conteo es mayor o igual al del paso 2 y hay filas de los últimos minutos.
- [ ] 6.2: filas en `env_metrics` (`ohmc` real, o `bme280` real/mock).
- [ ] 6.3: `db_starlink_health`, `mqtt_broker` y `db_meteo_data` en `up`.
- [ ] 6.4: el bridge conectado.

## 7. Limpieza (días después, con todo verificado)

```bash
docker volume rm starlink-measurement-station_starlink_db_data \
  starlink-measurement-station_station_config_db_data \
  starlink-measurement-station_grafana_data starlink-measurement-station_mosquitto_data
```

## Volver atrás

```bash
cd ~/leo-measurement-station && docker compose --profile real down
cd ~/starlink-measurement-station && docker compose up -d \
  broker acquisition starlink_db station_config_db consumer backend grafana
```

Los volúmenes viejos no se tocaron, así que la pila anterior vuelve con sus datos. Las
mediciones tomadas mientras corrió la pila nueva quedan solo en los volúmenes nuevos.

## Problemas posibles

| Síntoma | Causa probable | Qué hacer |
| --- | --- | --- |
| `container name "/starlink-health-db" is already in use` | La pila vieja sigue arriba | Repetir el paso 3 |
| `port is already allocated` (1883, 3000 u 8000) | Ídem | Ídem |
| `password authentication failed` en los consumers o la API | El `.env` nuevo no tiene las contraseñas de antes | Copiarlas del `.env` viejo (paso 1) y `docker compose up -d` |
| `meteo_consumer` reiniciándose | No resuelve `broker` o `meteo_db` | `docker compose logs meteo_consumer` |
| "Payload meteorológico inválido … pressure_hpa" | El BME280 lee fuera de rango (ver 16/10) | Revisar el sensor; mientras tanto, `mock_bme280` |
| El ESP32 no publica | El firmware tiene escrita otra IP de la RPi5 | `ESP32_WIFI_MQTT.md`; pedir reserva DHCP para la RPi5 |
| `submodule components/meteo: Permission denied (publickey)` | La RPi5 no tiene clave para el repo de Fede | Usar la URL HTTPS (paso 0) |
