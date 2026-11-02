# ADR-001 — Separación de consumers MQTT por dominio

**Estado:** Aceptado
**Fecha:** 2026-11-01
**Proyecto:** LEO Measurement Station — FCEFyN, UNC

## Contexto

El diseño inicial de la estación contemplaba un único proceso denominado **Consumer Router**, suscripto al broker MQTT y responsable de determinar, según el tópico recibido, la base de datos correspondiente.

Bajo ese diseño, los mensajes del dominio Starlink eran persistidos en `starlink_health`, mientras que los mensajes meteorológicos eran persistidos en `meteo_data`.

La separación de las bases de datos ya respondía al patrón **Database per Service**, permitiendo mantener independientes los dominios de telemetría de red y datos ambientales.

Durante el desarrollo de ambos subsistemas se implementaron consumers independientes:

- el subsistema Starlink desarrolló su lógica de adquisición, validación y persistencia de métricas de red;
- el subsistema meteorológico desarrolló un consumer específico para datos provenientes del ESP32/BME280 y de fuentes meteorológicas externas.

Mantener un Consumer Router único implicaría volver a acoplar ambos dominios en un mismo proceso y requerir que dicho componente conozca simultáneamente los contratos y mecanismos de persistencia de Starlink y meteorología.

## Decisión

Se reemplaza el Consumer Router único del diseño inicial por **dos consumers MQTT independientes, uno por dominio**, manteniendo un único broker MQTT compartido.

La arquitectura adoptada es:

```text
                                 ┌─► starlink_consumer ─► starlink_health
Productores ─► Mosquitto MQTT ───┤
                                 └─► meteo_consumer ────► meteo_data
```

### Consumer Starlink

Responsable exclusivamente del dominio de telemetría de red.

Suscripción MQTT:

```text
starlink/metrics/+
```

Destino:

```text
starlink_health
```

Este consumer valida y persiste las métricas obtenidas por el subsistema Starlink.

### Consumer meteorológico

Responsable exclusivamente del dominio ambiental.

Suscripciones MQTT:

```text
meteo/sensor/+
meteo/external/+
```

Destino:

```text
meteo_data
```

Este consumer valida y persiste tanto las mediciones provenientes de sensores locales como las provenientes de fuentes meteorológicas externas.

## Motivación

La separación permite mantener límites explícitos entre los dos dominios del sistema.

Cada consumer conoce únicamente:

- los tópicos MQTT correspondientes a su dominio;
- el contrato de datos de su dominio;
- el esquema de la base de datos que administra.

También extiende el aislamiento ya existente en la capa de persistencia a la capa de consumo. Una falla en el consumer meteorológico no detiene la persistencia de métricas Starlink, y una falla en el consumer Starlink no detiene la persistencia meteorológica.

Los dos procesos continúan funcionando concurrentemente mediante el mismo broker MQTT, por lo que la separación no modifica el carácter asíncrono del sistema ni impide la adquisición simultánea de ambos tipos de datos.

## Consecuencias

**Positivas**

- Menor acoplamiento entre los dominios Starlink y meteorológico.
- Aislamiento de fallos en la capa de consumo.
- Consumers más pequeños y con una única responsabilidad.
- Desarrollo y pruebas independientes para cada subsistema.
- Cada repositorio mantiene la implementación correspondiente a su dominio.
- Las bases `starlink_health` y `meteo_data` continúan siendo independientes.
- El repositorio de integración no necesita duplicar lógica de persistencia.

**Costos**

- Se ejecutan dos procesos/containers de consumo en lugar de uno.
- Ambos consumers mantienen conexiones independientes con Mosquitto.
- La configuración de despliegue debe administrar dos servicios.

El overhead adicional se considera aceptable para la Raspberry Pi 5 utilizada como nodo local y para la frecuencia de publicación prevista por el sistema.

## Organización del código

La implementación de cada consumer permanece en el repositorio correspondiente a su dominio:

```text
tesis-sensor-node
└── meteo_consumer

starlink-measurement-station
└── starlink_consumer
```

El repositorio:

```text
A-F-Developers/leo-measurement-station
```

es responsable de integrar y orquestar ambos componentes junto con Mosquitto, TimescaleDB y Grafana.

El repositorio común no duplica el código fuente de los consumers.

## Relación con el diseño anterior

Esta decisión constituye una evolución del diseño inicial y no una modificación del patrón Database per Service.

Se mantiene:

```text
Starlink     → starlink_health
Meteorología → meteo_data
```

Lo que cambia es el componente responsable de consumir los mensajes MQTT:

```text
Diseño inicial:
MQTT → Consumer Router → ambas bases

Diseño adoptado:
MQTT → starlink_consumer → starlink_health
     → meteo_consumer    → meteo_data
```

La correlación entre ambos dominios continúa realizándose posteriormente a nivel de visualización y análisis, sin compartir las bases de datos ni acoplar los mecanismos de persistencia.

## Alternativa descartada

Se consideró conservar un único Consumer Router capaz de procesar todos los tópicos MQTT.

Aunque técnicamente viable, esta alternativa introduce una dependencia entre ambos dominios: el proceso debe conocer ambos contratos de datos, ambos gateways de persistencia y ambas bases de datos.

Dado que los consumers independientes ya existen como parte natural de cada subsistema, se decidió preservar esa separación también en la integración final.
