# Andys Motors · Plan de mejora de observabilidad tras el incidente INC-2026-1114

**Evaluación Final Transversal · ADY1103 Monitoreo y Observabilidad · DuocUC San Joaquín**
**Autor:** Cristóbal Tapia · **Rol:** Ingeniero de Observabilidad e Infraestructura · **Fecha:** diciembre 2026

---

## Declaración de uso de IA

| Herramienta | Propósito específico | Prompts utilizados |
|---|---|---|
| Claude (Anthropic) | Analizar las instrucciones, la pauta y el post-mortem; generar la plantilla de este informe y los archivos base de configuración (Prometheus, Grafana, CloudWatch Agent, script AWS CLI) que luego adapté, desplegué y validé en mi entorno | "necesito un paso a paso explicativo para realizar el examen, te adjunte la pauta de evaluacion e instrucciones y tambien el mensaje enviado por el profesor..." *(agrega aquí los demás prompts que uses)* |
| *(otra, si aplica)* | | |

Todo el despliegue, la simulación, las capturas, los tiempos de detección y el análisis fueron ejecutados y verificados por el autor.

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

*(Completa con 1 párrafo: por qué en este rubro una visita agendada es dinero — conversión 21 % — y por qué los sábados de campaña concentran el riesgo.)*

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

*(Contrasta con los SLO que definiste en tu EP1/EP2 si eran distintos.)*

### 2.3 Causa raíz
Observabilidad diseñada desde la infraestructura (CPU, health checks) y no desde el negocio: las métricas de negocio existían en `/metrics` pero **nadie las recolectaba**, y los logs que registraban cada agendamiento descartado estaban en archivos locales.

### 2.4 Comportamiento observado en la simulación
*(Resume aquí lo que viste al correr `simular_incidente.py`: volúmenes, qué panel cambió con cada falla, con la bitácora como referencia.)*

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

**Justificación:** *(explica en 4–6 líneas: una sola instancia = menor costo y menos puntos de falla en laboratorio; `network_mode: host` para que Prometheus lea `localhost:808x`; Prometheus/Grafana para métricas de alta resolución sin costo por métrica; CloudWatch para logs centralizados, alarmas administradas y SNS sin servidor propio; en producción el monitoreo iría en una instancia separada — ver proyección 4.6.)*

### 4.2 Métricas de infraestructura (Prometheus + exporters)
- Configuración: [`monitoreo/prometheus/prometheus.yml`](monitoreo/prometheus/prometheus.yml) (comentado), reglas en [`reglas.yml`](monitoreo/prometheus/reglas.yml), stack en [`docker-compose.yml`](monitoreo/docker-compose.yml).
- Retención: 15 días o 2 GB (lo primero que ocurra).
- 9 targets UP: ![targets](evidencias/01-prometheus-targets.png)
- Consultas PromQL y sus evidencias: [`promql/consultas.md`](promql/consultas.md)

### 4.3 Instrumentación y logs
- Las plataformas ya exponen métricas de negocio (`agendamientos_*`, `oportunidades_*`, `pagos_total`, `monto_transado_clp_total`).
- CloudWatch Agent: [`cloudwatch/amazon-cloudwatch-agent.json`](cloudwatch/amazon-cloudwatch-agent.json) → Log Group `/andysmotors/plataformas`, un stream por plataforma, retención 30 días.
- Métricas personalizadas por filtro métrico (namespace `AndysMotors/Negocio`): `AgendamientosDescartados`, `OportunidadesHuerfanas`, `PagosRechazados`, `ErroresAplicacion`, `LatenciaPagosMs`. Script: [`cloudwatch/crear_observabilidad_aws.sh`](cloudwatch/crear_observabilidad_aws.sh).
- Dashboard unificado CloudWatch: ![cw](evidencias/10-cloudwatch-dashboard.png)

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
| AM-EFT-Pagos-Rechazos | PagosRechazados | Sum ≥ 3 en 2 de 2 min | Rechazos sostenidos sobre el 4 % normal |
| AM-EFT-Pagos-Latencia | LatenciaPagosMs | Avg ≥ 2000 ms, 2 de 2 min | SLO de latencia |

Evidencias: ![alarma](evidencias/11-alarma-en-alarm.png) ![correo](evidencias/12-correo-sns.png)

### 4.5 Estrategia FinOps: etiquetado

| Clave | Valor | Recursos |
|---|---|---|
| Entorno | laboratorio | todos |
| Responsable | equipo-sre | todos |
| CentroDeCostos | cc-100-ti | todos |
| Proyecto | andysmotors-observabilidad | todos |
| Plataforma | transversal | EC2, EBS, SG, Log Group, SNS, alarmas, dashboard |

![tags](evidencias/13-tags.png)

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
- *(Agrega el costo real de tu laboratorio: horas de t3.medium × 0,0416 + Logs; y la captura de AWS/Usage o Pricing Calculator.)*

### 4.7 Evidencias dinámicas

| Dashboard | Falla | GIF / video |
|---|---|---|
| Infraestructura | `db_lenta` + `gateway_lento` | ![infra](evidencias/gif-infra.gif) |
| Negocio | `agenda_silenciosa` + `gateway_rechazos` | ![negocio](evidencias/gif-negocio.gif) |
| Costos y Pérdidas | todo el incidente | ![costos](evidencias/gif-costos.gif) |

Bitácora de la simulación: [`evidencias/bitacora_incidente.csv`](evidencias/)

### 4.8 Tiempos de detección (bitácora vs. mi solución)

| Falla | Hora real ON (bitácora) | Primera señal en Grafana | Alarma CloudWatch / correo | Tiempo de detección |
|---|---|---|---|---|
| agenda_silenciosa | | | | |
| db_lenta | | | — | |
| gateway_lento | | | | |
| crm_huerfano | | | | |
| gateway_rechazos | | | | |
| **Post-mortem** | 10:12 | — | ninguna | **3 h 08 min** |

## 5. Conclusiones
*(3–4 párrafos: (1) la falla más cara era invisible para la infraestructura y visible en una métrica de negocio; (2) tiempos de detección logrados vs. 3 h 08 min; (3) relación costo-beneficio; (4) límites y siguientes pasos: AC-8 a AC-10, Alertmanager, réplica de lectura.)*
