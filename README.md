# Andys Motors · Plan de mejora de observabilidad tras el incidente INC-2026-1114

**Evaluación Final Transversal · ADY1103 Monitoreo y Observabilidad · DuocUC San Joaquín**
**Autor:** Cristóbal Tapia · **Rol:** Ingeniero de Observabilidad e Infraestructura · **Fecha:** diciembre 2026

---

## Declaración de uso de IA

| Herramienta | Propósito específico | Prompts utilizados |
|---|---|---|
| Claude (Anthropic) | Analizar las instrucciones, la pauta y el post-mortem; generar el código Terraform, la configuración de Prometheus/Grafana/CloudWatch y los dashboards; operar la consola AWS y Grafana desde el navegador para ejecutar la simulación y tomar las capturas; redactar este informe y la presentación. El autor revisó, desplegó (`terraform apply`) y validó el resultado | "necesito un paso a paso explicativo para realizar el examen, te adjunte la pauta de evaluacion e instrucciones y tambien el mensaje enviado por el profesor..." "prepara los archivos para lanzar la infra por terraform, usa lo que hay en el repo como ayuda"; "realiza la evaluacion y toma la evidencia necesaria, realiza todo los entregables" |

El autor lanzó la infraestructura con Terraform, supervisó la simulación y revisó las evidencias, los tiempos de detección y el análisis.

---

## Índice
1. [Introducción](#1-introducción)
2. [Planteamiento del problema](#2-planteamiento-del-problema)
3. [Objetivos de la observabilidad](#3-objetivos-de-la-observabilidad)
4. [Desarrollo de la solución](#4-desarrollo-de-la-solución)
5. [Conclusiones](#5-conclusiones)

---

## 1. Introducción

Andys Motors comercializa vehículos nuevos y usados en cinco sucursales (Santiago Centro, Providencia, Maipú, Concepción y Viña del Mar). Su sitio web no vende directamente: permite consultar el catálogo, solicitar contacto y **agendar visitas**; la venta la cierra un ejecutivo en el **CRM** y la reserva se cobra en **Pagos**, que autoriza con un **proveedor externo**. Ticket promedio CLP 14,8 M, margen 9 %.

En el rubro automotor la venta no ocurre en el sitio web: ocurre en la sucursal, frente a un ejecutivo. Por eso la **visita agendada es el activo comercial más valioso** del canal digital: el 21 % de los agendamientos termina en una venta con un margen bruto de CLP 1.332.000, es decir, cada agendamiento vale en promedio CLP 279.720. Las campañas (como la Feria de Usados Certificados) concentran en pocas horas el mayor volumen del semestre, de modo que cualquier minuto de falla en un día de campaña cuesta varias veces más que en un día normal. Andys Motors depende además de un proveedor externo de pagos para cobrar reservas y pies, una dependencia que no controla pero que sí debe medir.

## 2. Planteamiento del problema

### 2.1 El incidente
El sábado 14/11/2026 (Feria de Usados Certificados), cuatro fallas encadenadas degradaron el servicio entre 10:12 y 14:50 sin que **ninguna alerta** se disparara. Lo detectó la sucursal Maipú a las 13:20. Impacto directo: **CLP 154.843.440**.

| Falla (escenario) | Ventana | Señal técnica | Señal de negocio |
|---|---|---|---|
| `agenda_silenciosa` | 10:12–14:50 | Ninguna (201, ~30 ms) | Confirmados planos vs. solicitados subiendo |
| `db_lenta` | 11:05–13:50 | +300–900 ms en stock/agenda/crm/pagos | Menos peticiones completadas |
| `gateway_lento` | 11:40–14:05 | p95 del proveedor 3–8 s | Menos pagos por minuto |
| `crm_huerfano` | 12:10–14:35 | Ninguna | Oportunidades sin cliente |
| `gateway_rechazos` | 12:30–14:20 | Más 402 en pagos | ~45 % rechazos (normal 4 %) |

### 2.2 Niveles de servicio afectados (SLI / SLO / SLA)

| SLI | SLO | SLA | Observado en el incidente | Resultado |
|---|---|---|---|---|
| Disponibilidad técnica (no-5xx) | ≥ 99,5 % | ≥ 99,0 % | 98,6 % (Pagos 85,9 %) | **Incumple SLA** |
| Latencia p95 Pagos | ≤ 2 s | ≤ 3 s | 7,4 s | **Incumple SLA** |
| Latencia p95 Sitio web | ≤ 2 s | ≤ 3 s | 1,9 s | Al límite |
| Éxito de negocio Agenda | ≥ 99 % | ≥ 98 % | **0 %** (10:12–14:50) | **Incumple SLA** |

Indicadores de respuesta: **MTTD 3 h 08 min**, MTTA 15 min, **MTTR 4 h 38 min**, 0 alertas automáticas. El presupuesto de error mensual de los tres SLO se consumió en un día.

Estos valores corporativos son los que se usan en esta solución como umbrales de color (semaforización) de los dashboards y como fundamento de las alarmas: verde = cumple el SLO, amarillo = viola el SLO pero cumple el SLA, rojo = viola el SLA.

### 2.3 Causa raíz
Observabilidad diseñada desde la infraestructura (CPU, health checks) y no desde el negocio: las métricas de negocio existían en `/metrics` pero **nadie las recolectaba**, y los logs que registraban cada agendamiento descartado estaban en archivos locales.

### 2.4 Comportamiento observado en la simulación
La simulación oficial (`simular_incidente.py`, velocidad x6, 62 minutos) se ejecutó el 10/12/2026 desde las **22:14:43 UTC (19:14:43 hora de Chile)** hasta las 23:16:24 UTC, como servicio `systemd` en la EC2. Antes se hizo una corrida de prueba de 20 minutos (`--velocidad 12`) para calibrar umbrales. Bitácora: [`evidencias/bitacora_incidente.csv`](evidencias/bitacora_incidente.csv).

| Falla | Qué mostró la solución |
|---|---|
| `agenda_silenciosa` | La infraestructura no se inmutó: Agenda siguió con p95 ≈ 5 ms y 100 % de disponibilidad. En el dashboard de Negocio, "visitas guardadas" cayó a 0 mientras "visitas pedidas" seguía en ~60/min, y el éxito de Agenda pasó a **rojo en 34 segundos** |
| `db_lenta` | La p95 de stock, crm, web y pagos subió de milisegundos a 1–2 s; pagos y web tocaron la línea del SLO de 2 s |
| `gateway_lento` | La p95 del proveedor externo pasó de ~470 ms a ~9,6 s y arrastró a Pagos (9,3 s, sobre el SLA de 3 s). La CPU siguió en verde |
| `crm_huerfano` | "Oportunidades con cliente asignado" cayó de 100 % a 4 % en menos de 2 minutos |
| `gateway_rechazos` | Los pagos no concretados pasaron de ~4 % a 16 % (rojo) y las respuestas 402 de Pagos subieron de ~3 % a 27 % |

Hallazgo adicional: **Pagos y el gateway operaban bajo el SLA de disponibilidad (~98,5–99 %) incluso antes de las fallas**, por errores del proveedor que el monitoreo anterior nunca midió.

El generador produce más tráfico que el día real (≈ 60 agendamientos/min contra ≈ 1,7/min del post-mortem). Por eso el dashboard de Costos muestra pérdidas por minuto mayores que las del incidente; la proyección financiera (4.6) usa los volúmenes del post-mortem.

## 3. Objetivos de la observabilidad

1. **Reducir el MTTD** de 3 h 08 min a **menos de 5 minutos** para cualquiera de las cinco fallas.
2. Medir el **negocio** (agendamientos, oportunidades, pagos) y no solo la infraestructura.
3. **Centralizar los logs** de las seis plataformas y convertir eventos críticos en métricas y alarmas con aviso automático a soporte.
4. Traducir cada falla a **pesos perdidos por minuto**, para escalar con criterio financiero (el ticket P3 de pagos nunca debió ser P3).
5. **Atribuir el costo** de la observabilidad (tags) y demostrar que es marginal frente a la pérdida evitada.

## 4. Desarrollo de la solución

### 4.1 Arquitectura

```
                       EC2 andys-motors-eft (t3.medium · Amazon Linux 2023 · LabInstanceProfile)
                  +-------------------------------------------------------------------+
 Internet :80 --> | HAProxy :80 :8404                                                 |
                  |   web :8081  stock :8082  agenda :8083  crm :8084                 |
                  |   pagos :8085  gateway :8086  postgres :5432                      |
                  |      | /metrics (RED + negocio)        | /var/log/andysmotors/*.log |
                  |      v                                 v                          |
                  | Prometheus :9090 <- node_exporter :9100   CloudWatch Agent -------+--> CloudWatch Logs /andysmotors/plataformas
                  |      | reglas de grabación (p95, % éxito, CLP/min)                |      -> 5 filtros métricos (AndysMotors/Negocio)
                  |      v                                                            |      -> 4 alarmas -> SNS -> correo soporte
                  | Grafana :3000 (Infraestructura · Negocio · Costos y Pérdidas)     |      -> Dashboard AndysMotors-EFT-Incidente
                  +-------------------------------------------------------------------+
```

![arquitectura](evidencias/00-arquitectura.png)

Despliegue con Terraform: [`terraform/`](terraform/) (instancia, Security Group, Log Group, filtros, SNS, alarmas y dashboard).

**Justificación de la arquitectura:**

- **Una sola EC2 `t3.medium`** (arquitectura sugerida por el caso): 11 contenedores en 4 GB, menor costo y menos piezas que puedan fallar durante la simulación. Desplegada con **Terraform** (`terraform/`), por lo que es reproducible y destruible con un comando.
- **Prometheus + Grafana (Open Source)** para las métricas de alta resolución (scrape cada 15 s) que ya exponen las aplicaciones en `/metrics`: no tienen costo por métrica y permiten PromQL y *recording rules* para calcular p95, % de éxito y pérdidas en CLP por minuto.
- **`network_mode: host`** en el stack de monitoreo: dentro de los contenedores `localhost` es la EC2, así `prometheus.yml` usa las mismas direcciones que un `curl` desde la instancia y no queda acoplado al nombre de la red Docker del caso.
- **CloudWatch** para lo que conviene administrado: centralizar los logs de las seis plataformas (sobreviven aunque la EC2 muera), transformar eventos de log en **métricas personalizadas** mediante filtros, y **alarmas + SNS** que avisan a soporte sin mantener servidores de alertas.
- Grafana y Prometheus solo aceptan conexiones desde la IP del administrador (Security Group), y el Log Group tiene retención de 30 días para controlar el costo.
- En producción el monitoreo iría en una instancia separada de las plataformas (se considera en la proyección 4.6), para que una caída de la aplicación no apague también su observabilidad.

### 4.2 Métricas de infraestructura (Prometheus + exporters)
- Configuración: [`monitoreo/prometheus/prometheus.yml`](monitoreo/prometheus/prometheus.yml) (comentado), reglas en [`reglas.yml`](monitoreo/prometheus/reglas.yml), stack en [`docker-compose.yml`](monitoreo/docker-compose.yml).
- Retención: 15 días o 2 GB (lo primero que ocurra).
- 9 targets UP (6 plataformas + HAProxy + node_exporter + Prometheus):

![targets](evidencias/01-prometheus-targets.jpg)
![targets](evidencias/01b-prometheus-targets.jpg)
- Consultas PromQL (detalle en [`promql/consultas.md`](promql/consultas.md)), capturadas con todas las fallas activas:

| # | Falla que aísla | Evidencia |
|---|---|---|
| 1 | `db_lenta` y `gateway_lento`: p95 por plataforma | ![](evidencias/promql-1-latencia.jpg) |
| 2 | `gateway_lento`: p95 del proveedor externo (0,47 s → 9,6 s) | ![](evidencias/promql-2-gateway.jpg) |
| 3 | `gateway_rechazos`: % de respuestas 402 en Pagos (≈3 % → 27 %) | ![](evidencias/promql-3-rechazos.jpg) |
| 4 | Disponibilidad técnica por plataforma (SLI) | ![](evidencias/promql-4-disponibilidad.jpg) |
| 5 | CPU de la EC2: descarta un problema de capacidad | ![](evidencias/promql-5-cpu.jpg) |
| 6 | Targets por job (1 = todos UP) | ![](evidencias/promql-6-up.jpg) |

### 4.3 Instrumentación y logs
- Las plataformas ya exponen métricas de negocio (`agendamientos_*`, `oportunidades_*`, `pagos_total`, `monto_transado_clp_total`).
- CloudWatch Agent: [`cloudwatch/amazon-cloudwatch-agent.json`](cloudwatch/amazon-cloudwatch-agent.json) → Log Group `/andysmotors/plataformas`, un stream por plataforma, retención 30 días.
- Métricas personalizadas por filtro métrico (namespace `AndysMotors/Negocio`): `AgendamientosDescartados`, `OportunidadesHuerfanas`, `PagosRechazados`, `ErroresAplicacion`, `LatenciaPagosMs`. Script: [`cloudwatch/crear_observabilidad_aws.sh`](cloudwatch/crear_observabilidad_aws.sh).
- Dashboard unificado CloudWatch `AndysMotors-EFT-Incidente` (métricas personalizadas + consultas Logs Insights sobre los logs del incidente): ![cw](evidencias/10-cloudwatch-dashboard.jpg)
  *(La anotación del panel "Pagos rechazados" muestra el umbral inicial de 3; tras la calibración la alarma quedó en 10 y el JSON del repositorio ya lo refleja.)*

#### Trazabilidad de la métrica personalizada (de la línea de log al correo)

| Paso | Qué ocurre | Evidencia |
|---|---|---|
| 1 | Agenda escribe en su log JSON `"agendamiento descartado sin persistir"` con `sucursal` y `request_id`; el CloudWatch Agent lo envía al stream `agenda` | ![](evidencias/07-log-origen-logs-insights.jpg) ![](evidencias/02-log-group-streams.jpg) |
| 2 | El filtro métrico `AgendamientosDescartados` convierte cada línea en +1 en `AndysMotors/Negocio` | ![](evidencias/03-filtros-metricos.jpg) |
| 3 | La métrica cruza el umbral (≥ 1 por minuto) | ![](evidencias/06-metrica-cruza-umbral.jpg) |
| 4 | La alarma pasa a ALARM a las **22:27:33 UTC** y ejecuta la acción SNS en el mismo segundo | ![](evidencias/04-alarma-configuracion.jpg) ![](evidencias/04b-alarma-acciones-sns.jpg) ![](evidencias/11-alarma-en-alarm-historial.jpg) |
| 5 | SNS (suscripción confirmada) entrega el correo a soporte a las 19:27 (hora de Chile) | ![](evidencias/05-sns-suscripcion-confirmada.jpg) ![](evidencias/12-correo-sns-alarma.jpg) |

### 4.4 Umbrales y alarmas

| Señal | Verde | Amarillo | Rojo | Fundamento |
|---|---|---|---|---|
| Éxito Agenda | ≥ 99 % | 98–99 % | < 98 % | SLO 99 % / SLA 98 % del post-mortem |
| Latencia p95 | ≤ 2 s | 2–3 s | > 3 s | SLO 2 s / SLA 3 s |
| Disponibilidad | ≥ 99,5 % | 99–99,5 % | < 99 % | SLO / SLA de disponibilidad |
| Pagos fallidos | < 8 % | 8–15 % | > 15 % | Normal 4 %; doble = anomalía |
| CPU / RAM EC2 | < 70/75 % | 70–85 / 75–90 % | > 85/90 % | Capacidad t3.medium (4 GB) |

| Alarma CloudWatch | Métrica | Condición | Por qué |
|---|---|---|---|
| **AM-EFT-Agenda-Descartados** (AC-5) | AgendamientosDescartados | Sum ≥ 1 en 1 min | Un descarte = una visita fantasma de CLP 279.720; el evento no debe existir |
| AM-EFT-CRM-Huerfanas | OportunidadesHuerfanas | Sum ≥ 1 en 1 min | Cada una = CLP 186.480 esperados |
| AM-EFT-Pagos-Rechazos | PagosRechazados | Sum ≥ 10 en 2 de 2 min | ~3x la tasa normal (4 % de ~80 pagos/min ≈ 3-4/min). Calibrado tras la corrida de prueba: con 3/min hubo un falso positivo |
| AM-EFT-Pagos-Latencia | LatenciaPagosMs | Avg ≥ 2000 ms, 2 de 2 min | SLO de latencia |

**Las 4 alarmas en ALARM durante la simulación:**

![alarmas](evidencias/11b-4-alarmas-en-alarm.jpg)

**Correo recibido por soporte (SNS):**

![correo](evidencias/12-correo-sns-alarma.jpg)

### 4.5 Estrategia FinOps: etiquetado

| Clave | Valor | Recursos |
|---|---|---|
| Entorno | laboratorio | todos |
| Responsable | equipo-sre | todos |
| CentroDeCostos | cc-100-ti | todos |
| Proyecto | andysmotors-observabilidad | todos |
| Plataforma | transversal | EC2, EBS, SG, Log Group, SNS, alarmas, dashboard |

![tags](evidencias/13-tags-finops.png)

![tags log group](evidencias/13a-tags-log-group.jpg)

### 4.6 Proyección financiera (AC-7)

**Costo mensual de la observabilidad en producción** (us-east-1, precios on-demand; validar en AWS Pricing Calculator):

| Componente | Supuesto | USD/mes |
|---|---|---|
| EC2 t3.medium dedicada a monitoreo | 0,0416 × 730 h | 30,37 |
| EBS gp3 30 GB | 0,08 × 30 | 2,40 |
| CloudWatch Logs – ingesta | ~5 GB/mes a nivel INFO × 0,50 | 2,50 |
| CloudWatch Logs – almacenamiento | ~5 GB × 0,03 (30 días) | 0,15 |
| Métricas personalizadas | 5 × 0,30 | 1,50 |
| Alarmas estándar | 4 × 0,10 | 0,40 |
| Dashboard CloudWatch | 1 × 3,00 | 3,00 |
| SNS correo | dentro de capa gratuita | 0,00 |
| **Total** | | **≈ 40,3 USD/mes ≈ CLP 38.300/mes ≈ CLP 460.000/año** |

**Pérdida evitable por incidente** (ventas perdidas del post-mortem escaladas a una ventana de impacto de ~25 min = detección ≤ 5 min + mitigación ~20 min):

| Origen | Pérdida real | Ventana real | Pérdida con observabilidad (25 min) |
|---|---|---|---|
| Agenda | 76.083.840 | 278 min | 6.842.000 |
| CRM | 12.121.200 | 145 min | 2.090.000 |
| Pagos | 53.213.400 | 160 min | 8.315.000 |
| **Total ventas perdidas** | **141.418.440** | | **≈ 17.247.000** |

- Pérdida evitada ≈ **CLP 124 M por incidente**, frente a **CLP 0,46 M/año** de observabilidad → la inversión se paga si evita el **0,4 %** de un solo incidente.
- Costo de observar: **CLP 0,87/min**; pérdida durante el incidente: **≈ CLP 557.000/min** (154,8 M / 278 min).
- **Costo real del laboratorio** (≈ 3 h de uso): EC2 t3.medium 3 h × USD 0,0416 ≈ USD 0,13; EBS 30 GB ≈ USD 0,01; CloudWatch Logs (< 0,1 GB) ≈ USD 0,05; métricas y alarmas prorrateadas < USD 0,05. **Total < USD 0,30 (≈ CLP 280)** para reproducir el incidente completo dos veces.

### 4.7 Evidencias dinámicas

| Dashboard | Falla | GIF / video |
|---|---|---|
| Infraestructura | `db_lenta` + `gateway_lento` | ![infra](evidencias/gif-infraestructura.gif) |
| Negocio | `agenda_silenciosa` + `gateway_rechazos` | ![negocio](evidencias/gif-negocio.gif) |
| Costos y Pérdidas | todo el incidente | ![costos](evidencias/gif-costos.gif) |

Los GIF son secuencias de capturas reales tomadas cada 25–30 s durante la simulación, con la hora de Chile en la esquina.

Capturas complementarias: [base](evidencias/20-base-negocio.jpg) · [infra base](evidencias/20-base-infraestructura.jpg) · [db_lenta](evidencias/21-infra-db-lenta.jpg) · [gateway_lento](evidencias/22-infra-gateway-lento.jpg) · [pagos y sucursales](evidencias/23-negocio-pagos-y-sucursales.jpg) · [pérdida por origen](evidencias/24-costos-perdida-por-origen.jpg) · [hito de detección del post-mortem](evidencias/25-costos-hito-deteccion-post-mortem.jpg) · [incidente completo](evidencias/26-costos-incidente-completo.jpg)

Bitácora de la simulación: [`evidencias/bitacora_incidente.csv`](evidencias/bitacora_incidente.csv)

### 4.8 Tiempos de detección (bitácora vs. mi solución)

| Falla | Hora real ON (bitácora) | Primera señal en Grafana | Alarma CloudWatch / correo | Tiempo de detección |
|---|---|---|---|---|
| agenda_silenciosa | 19:26:44 | 19:27:18 (éxito Agenda en rojo) | **19:27:33** (ALARM + correo) | **49 s** (≈ 5 min de incidente) |
| db_lenta | 19:35:34 | ~19:36:40 (p95 sube a 1–2 s) | — (sin alarma: p95 bajo el SLA de 3 s) | ~1 min en Grafana |
| gateway_lento | 19:41:23 | 19:42:10 (p95 proveedor 2,75 s) | **19:43:45** (AM-EFT-Pagos-Latencia) | **2 min 22 s** (≈ 14 min de incidente) |
| crm_huerfano | 19:46:24 | 19:47:05 (vinculación 93,8 % en rojo) | **19:47:51** (AM-EFT-CRM-Huerfanas) | **1 min 27 s** (≈ 9 min de incidente) |
| gateway_rechazos | 19:49:44 | 19:50:40 (pagos fallidos 10,4 % amarillo) | **19:51:16** (AM-EFT-Pagos-Rechazos) | **1 min 32 s** (≈ 9 min de incidente) |
| **Post-mortem** | 10:12 | — | ninguna | **3 h 08 min** |

Horas en hora de Chile; el reloj de la simulación corre 6 veces más rápido, por eso se indica la equivalencia en tiempo del incidente. Todas las fallas con alarma avisaron a soporte en menos de 2,5 minutos reales (menos de 15 minutos del día del incidente). Tras cada mitigación, las alarmas volvieron a OK y enviaron su correo de recuperación en 1 a 2,5 minutos ([alarmas en OK](evidencias/31-alarmas-recuperadas-ok.jpg), [correos ALARM/OK](evidencias/32-correos-alarm-y-ok.jpg)). Captura de la bitácora: [30-bitacora-simulacion.png](evidencias/30-bitacora-simulacion.png). En el post-mortem, a las 13:20 (hito de la simulación, 19:58) una sucursal recién reportaba el problema; con esta solución las 4 alarmas ya estaban en ALARM **antes de las 19:52**.

## 5. Conclusiones
**La falla más cara era invisible para la infraestructura.** Durante la simulación, Agenda siguió respondiendo en 5 ms con 100 % de disponibilidad mientras no guardaba ningún agendamiento. Mirar CPU y health checks habría repetido exactamente el post-mortem. Medir el resultado del negocio (agendamientos confirmados frente a solicitados) convirtió esa falla en un panel rojo en 34 segundos y en un correo a soporte en 49 segundos.

**De 3 h 08 min a minutos.** Las cuatro fallas con alarma se notificaron en 49 s a 2 min 22 s reales (de 4,5 a 14 minutos del día del incidente), frente a las 3 h 08 min del post-mortem. Además, la trazabilidad es completa: cada alarma se puede seguir hasta la línea de log que la originó, con su sucursal y `request_id`, gracias a la centralización en CloudWatch. Las piezas se complementan: Prometheus y Grafana dan resolución de 15 s y contexto técnico y de negocio; CloudWatch y SNS garantizan que el aviso llegue aunque nadie esté mirando un dashboard.

**El costo es marginal frente a la pérdida.** La observabilidad cuesta ≈ USD 40 al mes (≈ CLP 460 mil al año) y queda atribuida al centro de costos `cc-100-ti` mediante etiquetas. Un solo incidente como INC-2026-1114 costó CLP 154,8 millones; detectar en minutos y mitigar en ~25 reduce las ventas perdidas de ≈ CLP 141 millones a ≈ CLP 17 millones. La inversión se paga si evita el 0,4 % de un solo incidente.

**Límites y siguientes pasos.** La solución corre en una sola EC2 de laboratorio; en producción el monitoreo debe ir en una instancia separada (o en Amazon Managed Prometheus/Grafana) y conviene agregar Alertmanager para alertas desde PromQL (por ejemplo, la latencia de `db_lenta`, que hoy solo se ve en Grafana). Las acciones de proceso del post-mortem (AC-8: no desplegar en días de campaña; AC-9: reportes contra una réplica de lectura; AC-10: pruebas que verifiquen la persistencia) son las que evitan que las fallas ocurran; esta solución garantiza que, si ocurren, duren minutos y no horas.
