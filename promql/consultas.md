# Consultas PromQL – aislamiento de fallas (EFT ADY1103)

Las consultas 1 a 5 son de **infraestructura** (exigidas: mínimo 3). Cada una está optimizada:
agrega con `sum by` **antes** de `histogram_quantile` (menos series), usa ventanas de 2–5 min
(mayores que 4 × scrape de 15 s) y las más caras quedan como *recording rules* en
`monitoreo/prometheus/reglas.yml`, así el dashboard lee una serie ya calculada.

| # | Falla que aísla | Consulta | Umbral / lectura | Evidencia |
|---|---|---|---|---|
| 1 | `db_lenta`: qué plataformas se degradan por la BD | `histogram_quantile(0.95, sum by (servicio, le) (rate(http_request_duration_seconds_bucket[2m])))` | p95 > 2 s = viola SLO; > 3 s = viola SLA. Suben stock, agenda, crm y pagos; **web no** | `evidencias/promql-1-latencia.jpg` |
| 2 | `gateway_lento`: separar la culpa del proveedor externo de la nuestra | `histogram_quantile(0.95, sum by (le) (rate(dependencia_request_duration_seconds_bucket{destino="gateway-externo"}[2m])))` | Normal ~0,25 s; en la falla 3–8 s, mientras la CPU no cambia | `evidencias/promql-2-gateway.jpg` |
| 3 | `gateway_rechazos`: tasa de respuestas 402 en Pagos | `100 * sum(rate(http_requests_total{servicio="pagos",status_code="402"}[5m])) / sum(rate(http_requests_total{servicio="pagos"}[5m]))` | Normal ~4 %; en la falla ~45 % | `evidencias/promql-3-rechazos.jpg` |
| 4 | Disponibilidad técnica por plataforma (SLI del post-mortem) | `100 * (1 - ((sum by (servicio) (rate(http_requests_total{status_code=~"5.."}[5m])) or sum by (servicio) (rate(http_requests_total[5m])) * 0) / sum by (servicio) (rate(http_requests_total[5m]))))` | < 99,5 % viola SLO; < 99 % viola SLA | `evidencias/promql-4-disponibilidad.jpg` |
| 5 | Descartar que el problema sea capacidad de la EC2 | `100 * (1 - avg(rate(node_cpu_seconds_total{mode="idle"}[1m])))` | Se mantiene bajo durante todo el incidente: demuestra la "ceguera" de mirar solo CPU | `evidencias/promql-5-cpu.jpg` |
| 6 | Targets caídos, por job | `sum by (job) (up) / count by (job) (up)` | 1 = todos los targets del job responden; < 1 = alguno caído | `evidencias/promql-6-up.jpg` |

## Consultas de negocio y pérdidas (dashboards 2 y 3)

| Indicador | Consulta |
|---|---|
| Éxito de Agenda (%) | `100 * sum(rate(agendamientos_confirmados_total[5m])) / sum(rate(agendamientos_solicitados_total[5m]))` |
| Vinculación CRM (%) | `100 * sum(rate(oportunidades_vinculadas_total[5m])) / sum(rate(oportunidades_creadas_total[5m]))` |
| Pérdida Agenda (CLP/min) | `clamp_min(sum(rate(agendamientos_solicitados_total[5m])) - sum(rate(agendamientos_confirmados_total[5m])), 0) * 60 * 279720` |
| Pérdida CRM (CLP/min) | `clamp_min(sum(rate(oportunidades_creadas_total[5m])) - sum(rate(oportunidades_vinculadas_total[5m])), 0) * 60 * 186480` |
| Pérdida Pagos (CLP/min) | `clamp_min(sum(rate(pagos_total{resultado!="aprobado"}[5m])) - 0.04 * sum(rate(pagos_total[5m])), 0) * 60 * 0.22 * 1132200` |
| Pérdida acumulada del rango | `sum_over_time(perdida:total:clp_por_minuto[$__range:1m])` |

**Cómo sacar la evidencia:** Prometheus `http://<IP>:9090` → *Graph* → pegar la consulta →
pestaña *Graph* con rango 1 h, durante la falla correspondiente → captura con la hora visible.
