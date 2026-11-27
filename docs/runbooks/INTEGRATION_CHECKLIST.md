# Checklist de integración

Puntos compartidos entre los dos módulos. Migrado de `starlink-station-stack` y puesto al día
el 18/11/2026.

| # | Punto | Dueño | Estado | Desbloquea |
| --- | --- | --- | --- | --- |
| 1 | Broker compartido en la VM (`infrastructure/vm/mosquitto/`, puerto externo `5883`) | Ambos | ✅ Desplegado y verificado 19-20/8 | Que los mensajes de los dos módulos lleguen al mismo lugar |
| 2 | Autenticación del broker de la VM (`allow_anonymous false` + `password_file`) | Ambos | ✅ Cerrado 19-20/8: rechaza conexiones sin credenciales | Paso 5 de `CONNECTING.md` |
| 2b | Bridge del broker de la RPi5 hacia la VM (ADR-002) | Aldana | ✅ Resuelto 20/8: la red del LIT solo deja salir por 80/443; el bridge sale por el enlace Starlink (`eth0`) con una ruta específica | Datos Starlink en la VM |
| 2c | Mock o firmware de Fede publicando en el broker de la VM | Fede | 🔴 Sin empezar; necesita credenciales (no están en ningún repo) | Datos meteo en la VM |
| 3 | Persistencia meteo propia: `meteo_data` + `meteo_consumer` (ADR-001) | Fede | ✅ En `integration/meteo-stack` (submódulo `components/meteo`) | Que las métricas ambientales persistan |
| 7 | Pila pública en la VM (TimescaleDB + consumer + Grafana anónimo de solo lectura, QR) | Aldana | ✅ Desplegada el 20/8 con 1 GB de swap (`infrastructure/vm/stack/`) | El QR público |
| 8 | Pila integrada en este repo (`compose.yaml`, ADR-003) | Aldana | 🟡 Validada en una PC el 18/11 (perfil `mocks`: los dos consumers persisten, `/health` ve las dos bases, Grafana carga los 5 tableros). Falta desplegarla en la RPi5: `DESPLIEGUE_RPI5.md` | CA-01 ambiental, CA-04 |
| 9 | Imágenes de ambos módulos publicadas en GHCR | Ambos | 🟡 Starlink publica las suyas (`publish.yml`); meteo construye desde el submódulo | Desplegar sin compilar en la RPi5 |
| 10 | ESP32: BME280 no detectado (16/10) y broker con la IP vieja de la RPi5 | Fede | 🔴 Abierto. El 18/11 la RPi5 cambió de IP por DHCP y el ESP32 quedó `offline`. Pedir una reserva DHCP para la RPi5 | Mediciones reales del sensor |
| 11 | Quién implementa `GET /metrics/env*`, `POST /ingest/env` y `last_env_metric` de `/nodes` | Ambos | 🔴 Abierto | Contrato REST ambiental |
| 12 | Credenciales del OHMC en el `.env` de la RPi5 (perfil `real`, servicio `api_omixom`) | Ambos | 🔴 Pendiente | Datos meteorológicos reales con precipitación |

🔴 Sin empezar o bloqueado · 🟡 En progreso · ✅ Cerrado

## Bugs encontrados al desplegar el broker de la VM (corregidos)

Documentados en `docs/PROGRESS.md` de `starlink-measurement-station`. Resumen: el
healthcheck no se autenticaba (bucle infinito) y el `passwordfile` no era legible por el UID
de Mosquitto dentro del contenedor (se resolvió con permisos `644`; funciona, pero conviene
sacar el `:ro` de los montajes para que el entrypoint del contenedor haga el `chown`).

## Semántica `source`/`producer` de `env_metrics` (cerrada el 26/10)

- `source` ∈ {`real`, `mock`}: naturaleza del dato.
- `producer`: productor concreto (`bme280`, `open_meteo`, `ohmc`, …).
- Clave primaria `(time, node_id, source, producer)`.

Esquema autoritativo: `components/meteo/infrastructure/meteo-db/init_meteo_data.sql`.
