# LEO Measurement Station

Pila de integración de la estación de medición del LIT (FCEFyN, UNC) para el análisis
experimental de la red satelital LEO comercial Starlink, con sensado ambiental local y datos
meteorológicos externos. Es el nodo Córdoba de un testbed internacional de medición de Starlink.

Este repositorio no contiene el código de los subsistemas: los orquesta. Cada uno vive en su
propio repositorio y se incorpora como submódulo (ADR-001, ADR-003).

```
antena Starlink ──gRPC──▶ acquisition ─┐                     ┌─▶ starlink_consumer ─▶ starlink_health ─┐
ESP32 + BME280 ──WiFi/MQTT─────────────┼─▶ broker (Mosquitto) ┤                                       ├─▶ Grafana
OHMC (estación 89) ──HTTP─▶ api_omixom ┘          │           └─▶ meteo_consumer ────▶ meteo_data ─────┤
                                                  └─bridge─▶ broker de la VM (ADR-002)                  └─▶ API REST
```

## Estructura

| Ruta | Contenido |
| --- | --- |
| `compose.yaml` | Todos los servicios de la estación, con perfiles `mocks` y `real` |
| `components/starlink/` | Submódulo [`starlink-measurement-station`](https://github.com/AldanaPavetGarcia/starlink-measurement-station): extractor de la antena, simulador, consumer, API REST, tableros |
| `components/meteo/` | Submódulo [`tesis-sensor-node`](https://github.com/BlastNeos/tesis-sensor-node): firmware del ESP32, simuladores, integrador del OHMC, consumer meteorológico |
| `infrastructure/mosquitto/` | Configuración del broker; `conf.d/` para el bridge a la VM (no versionado) |
| `infrastructure/grafana/` | Fuentes de datos y proveedores de tableros de la Grafana común |
| `infrastructure/vm/` | Broker y pila pública de la VM de la cátedra (ADR-002) |
| `docs/adr/` | Decisiones de arquitectura de la integración |
| `docs/runbooks/` | Procedimientos: despliegue en la RPi5, VM, ESP32, pantalla de la RPi5, checklist |

## Servicios y perfiles

| Servicio | Perfil | Función |
| --- | --- | --- |
| `broker` | siempre | Mosquitto compartido (MQTT 5, QoS 1) |
| `starlink_db`, `station_config_db` | siempre | Telemetría de red (TimescaleDB) y catálogo de nodos |
| `starlink_consumer` | siempre | `starlink/metrics/+` → `starlink_health` |
| `meteo_db`, `meteo_consumer` | siempre | `meteo/sensor/+`, `meteo/external/+` → `meteo_data` |
| `backend` | siempre | API REST (`/api/v1`, puerto 8000) |
| `grafana` | siempre | Tableros (puerto 3000) |
| `mock_starlink`, `mock_bme280`, `mock_open_meteo` | `mocks` | Simuladores, para desarrollo sin hardware |
| `acquisition`, `api_omixom` | `real` | Antena Starlink y estación del OHMC |

`mock_starlink` y `acquisition` publican en el mismo tópico: nunca se levantan juntos.

## Levantar en una PC (simuladores)

```bash
git clone --recurse-submodules git@github.com:A-F-Developers/leo-measurement-station.git
cd leo-measurement-station
cp .env.example .env
docker compose --profile mocks up -d --build
```

- Grafana: <http://localhost:3000> (usuario y contraseña del `.env`).
- API: <http://localhost:8000/api/v1/docs>. Salvo `/health`, pide el encabezado `X-API-Key`.
- Mensajes en el broker: `docker compose exec broker mosquitto_sub -t '#' -v`.

Para bajar todo: `docker compose --profile mocks down` (con `-v` también se borran los datos).

## Producción en la RPi5

```bash
docker compose --profile real up -d
```

La migración desde la pila anterior, conservando los datos medidos desde agosto, está en
[`docs/runbooks/DESPLIEGUE_RPI5.md`](docs/runbooks/DESPLIEGUE_RPI5.md).

## Documentación

- Decisiones: [ADR-001](docs/adr/ADR-001-separacion-consumers-por-dominio.md) (un consumer por
  dominio), [ADR-002](docs/adr/ADR-002-topologia-vm-catedra.md) (VM de la cátedra),
  [ADR-003](docs/adr/ADR-003-integracion-componente-starlink.md) (integración del componente
  Starlink).
- Runbooks: [despliegue en la RPi5](docs/runbooks/DESPLIEGUE_RPI5.md),
  [conexión a la VM](docs/runbooks/CONNECTING.md),
  [ESP32 por WiFi/MQTT](docs/runbooks/ESP32_WIFI_MQTT.md),
  [pantalla DSI de la RPi5](docs/runbooks/RPI5_PANTALLA_DSI.md),
  [checklist de integración](docs/runbooks/INTEGRATION_CHECKLIST.md).
- Parche temporal en la RPi5: [IP secundaria para el ESP32](infrastructure/rpi5/esp32-ip-legacy/README.md)
  (mientras el firmware tenga escrita la IP vieja de la RPi5).
- Especificaciones de cada subsistema (SRS, ADR, DER, API, plan de pruebas): en el `docs/` de cada
  submódulo.

## Seguridad

Ninguna credencial real se versiona: `.env`, `infrastructure/mosquitto/conf.d/*.conf` y el
`passwordfile` de la VM están en `.gitignore`. Cambiar `BACKEND_API_KEY` y las contraseñas del
`.env.example` antes de cualquier despliegue real.
