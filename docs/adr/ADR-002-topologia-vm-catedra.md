# ADR-002 — Topología con la VM de la cátedra: broker compartido, bridge saliente y pila pública

**Estado:** Aceptado
**Fecha:** 2026-08-19 (enmiendas del 2026-08-20)
**Proyecto:** LEO Measurement Station — FCEFyN, UNC

Migrado de `starlink-station-stack` (ADR-01 de ese repo) y del ADR-20 de
`starlink-measurement-station`.

## Contexto

La cátedra ofreció una VM con IP pública para que los dos módulos se conecten sin depender de
estar en la misma red: la RPi5 está en la red del LIT, la PC y el ESP32 de Fede pueden estar en
otra, y ninguna tiene IP pública. La VM tiene 964 MB de RAM y 9,7 GB de disco, y solo expone
los puertos TCP 5000–6000, 8080 y 443.

Al conectar la RPi5 apareció una restricción adicional: la red del LIT solo permite conexiones
salientes por los puertos 80 y 443. La RPi5, en cambio, tiene un segundo enlace propio, el
terminal Starlink (`eth0`), sin esa restricción.

## Decisión

1. **La VM aloja un broker Mosquitto con autenticación** (`allow_anonymous false`,
   `password_file`), publicado en el puerto externo `5883` (`infrastructure/vm/mosquitto/`).
2. **La RPi5 conserva su broker local como fuente de verdad** y replica `starlink/#` hacia la
   VM con un **bridge de Mosquitto solo de salida** (`out`). La conexión sale por `eth0` con una
   ruta específica hacia la IP de la VM, sin abrir puertos entrantes en el LIT. La configuración
   del bridge vive en `infrastructure/mosquitto/conf.d/bridge.conf`, fuera del repositorio,
   porque Mosquitto no admite variables de entorno y el archivo lleva credenciales.
3. **Enmienda del 20/8:** a pedido del director, la VM también corre una pila pública
   (`infrastructure/vm/stack/`): TimescaleDB con parámetros reducidos, un consumer con usuario
   MQTT propio y Grafana con acceso anónimo de solo lectura, accesible por QR. Para que entre en
   la memoria disponible se agregó 1 GB de swap. Las imágenes se descargan de GHCR; en la VM no
   se compila nada.

## Motivación

- Un broker con IP pública permite que cualquier productor autorizado publique desde cualquier
  red, sin VPN.
- El bridge saliente resuelve la restricción de puertos del LIT sin pedir cambios a la red de la
  universidad y sin exponer la RPi5.
- Mantener el broker local como fuente de verdad hace que la estación siga midiendo y guardando
  aunque se caiga la VM o el enlace hacia ella.

## Consecuencias

**Positivas**

- Los datos de la estación quedan accesibles desde Internet (Grafana público) sin exponer la
  RPi5.
- La administración remota reutiliza la misma VM: un túnel SSH inverso desde la RPi5, con un
  usuario sin shell y el puerto reenviado solo en loopback (documentado en `docs/PROGRESS.md` de
  `starlink-measurement-station`).

**Negativas o pendientes**

- El tráfico MQTT hacia la VM no está cifrado (sin TLS); las credenciales viajan en claro.
- El tráfico del bridge sale por el mismo enlace Starlink que se mide (≈ 500 bytes por minuto,
  despreciable, pero forma parte de la descripción del experimento).
- La VM tiene poca memoria: la pila pública retiene un mes de datos.
- El rol anónimo de Grafana se asigna por organización, así que el público ve también el tablero
  técnico.

## Alternativas descartadas

| Alternativa | Motivo |
| --- | --- |
| Pila completa solo en la VM | Riesgo de falta de memoria con tres instancias de PostgreSQL; la RPi5 tiene 8 GB y ya estaba validada con la antena |
| Un broker aislado por módulo | Es el problema que se quería resolver: los mensajes de un módulo no llegaban al otro |
| VPN entre redes (Tailscale, WireGuard) | Más compleja de operar; la VM ofrecida por la cátedra resuelve lo mismo |
| La RPi5 como cliente directo del broker de la VM | Perdería el broker local como fuente de verdad ante cortes del enlace |
