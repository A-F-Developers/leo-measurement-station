# ADR-003 — Integración del componente Starlink en la pila común

**Estado:** Propuesto
**Fecha:** 2026-11-18
**Proyecto:** LEO Measurement Station — FCEFyN, UNC

## Contexto

Este repositorio integra los dos subsistemas de la estación. Hasta ahora orquestaba solo el
dominio meteorológico (broker, `meteo_db`, `meteo_consumer`, `api_omixom`), con el código de
Fede como submódulo en `components/meteo`.

El subsistema Starlink (`starlink-measurement-station`) tiene su propio `docker-compose.yml` y
corre así en la RPi5 desde agosto. El intento anterior de unir ambas pilas
(`starlink-station-stack`, 26/10) las levantaba con dos composes sobre una red Docker externa
compartida, lo que obligaba a coordinar nombres de red, el orden de arranque y dos `.env`.

## Decisión

1. El código Starlink se incorpora como **submódulo** en `components/starlink`, siguiendo el
   mismo criterio que `components/meteo`: este repositorio orquesta y no duplica código
   (ADR-001).
2. Un **único `compose.yaml`** declara todos los servicios, con **un solo broker** (`broker`).
   Los servicios de infraestructura de ambos dominios corren siempre; los productores se eligen
   por perfil:
   - `mocks`: `mock_starlink`, `mock_bme280` y `mock_open_meteo`, para desarrollo sin hardware.
   - `real`: `acquisition` (antena) y `api_omixom` (OHMC), para la RPi5.
3. **Una sola Grafana** con las dos bases como fuentes de datos y los tableros de cada componente
   montados desde su submódulo (carpetas Starlink y Meteorología). Incluye "Correlación
   Red-Clima", que combina ambas bases por tiempo.
4. La API REST del componente Starlink recibe la conexión a `meteo_db`, de modo que `/health`
   informa el estado de las dos bases.
5. Los servicios Starlink conservan sus nombres de contenedor (`starlink-health-db`,
   `starlink-consumer`, etc.) para que los runbooks y scripts existentes sigan funcionando.
6. La migración de la RPi5 **copia** los volúmenes del proyecto anterior a los del proyecto nuevo
   (`docs/runbooks/DESPLIEGUE_RPI5.md`), en lugar de reutilizarlos como externos: así la pila
   anterior queda intacta como respaldo hasta confirmar la nueva.

## Motivación

- Un solo archivo y un solo `.env` reducen los pasos del despliegue y los puntos de falla
  (CA-06: reproducibilidad).
- Los perfiles impiden por construcción que el simulador Starlink y el extractor real publiquen a
  la vez en el mismo tópico.
- Fijar cada submódulo a una rama da trazabilidad: la versión desplegada de cada componente queda
  registrada en este repositorio.

## Consecuencias

**Positivas**

- `docker compose --profile mocks up` levanta el sistema completo en cualquier PC; validado el
  18/11/2026 (los dos consumers persisten, `/health` ve las dos bases, Grafana carga los cinco
  tableros con sus tres fuentes de datos).
- El compose de integración de `starlink-station-stack` (`infra/rpi5-union/`) queda reemplazado.

**Negativas**

- Clonar requiere `--recurse-submodules` y acceso a los dos repositorios de origen.
- Las imágenes del componente meteorológico se construyen en el destino hasta que se publiquen en
  GHCR.
- El componente Starlink usa Mosquitto 2.0.18 en su compose propio y este repositorio 2.0.21; el
  broker que vale es el de este repositorio.
