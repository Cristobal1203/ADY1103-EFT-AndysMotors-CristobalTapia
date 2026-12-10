# Guía paso a paso · EFT ADY1103 Monitoreo y Observabilidad (Andys Motors)

> Archivo de trabajo personal (no es parte del entregable; no lo subas al repo si no quieres).
> Todo lo que está en esta carpeta `EFT/` **sí** es la base de tu repositorio público.

---

## 0. Qué te piden y dónde están los puntos

| Bloque | Peso | Qué hay que mostrar |
|---|---|---|
| **Encargo (repo GitHub)** | **30 %** | README-informe, Prometheus comentado, 3+ PromQL, CloudWatch unificado, alarma+SNS, tags, proyección financiera, GIFs |
| **Presentación (reunión ejecutiva, 10-15 min, sin consola)** | **70 %** | Alertas (9 %), arquitectura (9 %), lenguaje mixto (9 %), Grafana con GIFs (9 %), **trazabilidad log → métrica → alarma → correo (18 %)**, dashboard de costos (8 %), FinOps (8 %) |

**Conclusión práctica:** la nota la define la presentación, y su ítem más pesado (18 %) es mostrar con capturas secuenciales el camino completo de la métrica personalizada en AWS. Planifica las capturas para eso desde el inicio (fase 7).

### Las 5 fallas que tu solución debe detectar

| Escenario | Qué la delata | Dónde la verás |
|---|---|---|
| `agenda_silenciosa` | Solicitados suben, confirmados planos | Negocio (Grafana) + **alarma AgendamientosDescartados** (CloudWatch) |
| `db_lenta` | p95 sube en stock/agenda/crm/pagos | Infraestructura |
| `gateway_lento` | p95 del proveedor 3–8 s, CPU normal | Infraestructura + alarma latencia pagos |
| `crm_huerfano` | Vinculadas dejan de seguir a creadas | Negocio + alarma CRM |
| `gateway_rechazos` | 402 en pagos ~45 % | Infraestructura + Negocio + alarma rechazos |

---

## 1. Archivos que ya tienes listos en `EFT/`

```
EFT/
├── README.md                          ← plantilla del informe (completa los textos en cursiva)
├── .gitignore
├── monitoreo/
│   ├── docker-compose.yml             ← Prometheus + Grafana + node_exporter (network_mode: host)
│   ├── .env.example                   ← clave de Grafana
│   ├── prometheus/prometheus.yml      ← 4 jobs, 9 targets, comentado
│   ├── prometheus/reglas.yml          ← recording rules: p95, % éxito, pérdidas CLP/min
│   └── grafana/
│       ├── provisioning/…             ← datasource y carga automática de dashboards
│       └── dashboards/01-infraestructura.json · 02-negocio.json · 03-costos-perdidas.json
├── cloudwatch/
│   ├── amazon-cloudwatch-agent.json   ← 6 logs → /andysmotors/plataformas
│   ├── crear_observabilidad_aws.sh    ← filtros, SNS, 4 alarmas, dashboard, tags (CloudShell)
│   └── dashboard_cloudwatch.json      ← dashboard unificado (métricas + Logs Insights)
├── promql/consultas.md                ← 6 consultas de fallas con umbral y nombre de evidencia
└── evidencias/                        ← aquí van capturas, GIFs y bitácora
```

Los 3 dashboards de Grafana se cargan **solos** al levantar el stack (umbrales con colores, unidades, ejes y descripción ya configurados). Revísalos y ajusta lo que quieras en la UI.

---

## 2. Fase 0 – Preparación en tu PC (15 min)

### 2.1 Destruye el entorno de la EP4
Usa los mismos nombres (`/andysmotors/plataformas`, `AndysMotors/Negocio`) y consume tope del lab.

```powershell
cd $HOME\Documents\Monitoreo
# Actualiza credenciales del Learner Lab en $HOME\.aws\credentials primero
terraform destroy
aws cloudwatch delete-alarms --alarm-names AM-FinOps-CostoPutMetricData --region us-east-1
```

### 2.2 Crea el repositorio público
En GitHub: **New repository** → `ADY1103-EFT-AndysMotors-CristobalTapia` → **Public** → sin README.

```powershell
cd $HOME\Documents\Monitoreo\EFT
git init
git add .
git commit -m "Estructura base EFT: Prometheus, Grafana, CloudWatch"
git branch -M main
git remote add origin https://github.com/Cristobal1203/ADY1103-EFT-AndysMotors-CristobalTapia.git
git push -u origin main
```

> Si no quieres que la guía quede en el repo: `git rm --cached GUIA_EFT_paso_a_paso.md` y agrégala al `.gitignore`.

---

## 3. Fase 1 – Crear la EC2 (10 min)

> **Con Terraform (recomendado):** sigue `terraform/README.md`. Un `terraform apply` reemplaza las fases 1 a 5
> (EC2, entorno del caso, Prometheus/Grafana, CloudWatch Agent, filtros, SNS, alarmas, dashboard y tags).
> Después solo confirmas el correo de SNS, sacas las capturas de las fases 3-5 y sigues en la **fase 6**.
> En ese caso **no** ejecutes `cloudwatch/crear_observabilidad_aws.sh` (crearía todo dos veces).
> Lo de abajo es el camino manual equivalente.

**EC2 → Lanzar instancia:**

| Campo | Valor |
|---|---|
| Nombre | `andys-motors-eft` (**exacto**: el script de AWS lo busca por este nombre) |
| AMI | Amazon Linux 2023 |
| Tipo | **t3.medium** |
| Par de claves | vockey |
| Almacenamiento | 30 GiB gp3 |
| Perfil IAM (detalles avanzados) | **LabInstanceProfile** |
| Etiquetas (agregar en el asistente) | Entorno=laboratorio · Responsable=equipo-sre · CentroDeCostos=cc-100-ti · Proyecto=andysmotors-observabilidad · Plataforma=transversal (marca "instancias" y "volúmenes") |

**Security group `andys-motors-eft-sg`:**

| Puerto | Origen | Para qué |
|---|---|---|
| 22 | 0.0.0.0/0 | EC2 Instance Connect |
| 80 | 0.0.0.0/0 | Sitio Andys Motors |
| 3000 | Mi IP | Grafana |
| 9090 | Mi IP | Prometheus |
| 8404 | Mi IP | HAProxy stats |

**Por qué:** 3000/9090 solo a tu IP = el monitoreo no queda expuesto (lo puedes mencionar en la defensa).

---

## 4. Fase 2 – Levantar el entorno del caso (15 min)

Conéctate con **EC2 Instance Connect** (usuario `ec2-user`):

```bash
sudo dnf install -y docker git python3
sudo systemctl enable --now docker
sudo usermod -aG docker ec2-user
sudo mkdir -p /usr/local/lib/docker/cli-plugins
sudo curl -fsSL https://github.com/docker/compose/releases/download/v2.29.7/docker-compose-linux-x86_64 \
  -o /usr/local/lib/docker/cli-plugins/docker-compose
sudo chmod +x /usr/local/lib/docker/cli-plugins/docker-compose
exit
```

Vuelve a conectarte y:

```bash
cd ~
git clone https://github.com/asanchezo-duoc/ADY1103-Activities.git
cd ~/ADY1103-Activities/Casos/AndysMotors/demo
cp .env.example .env
sed -i 's/^DB_PASSWORD=.*/DB_PASSWORD=Andys.Lab_2026/' .env
sed -i 's/^ANDYS_ADMIN_TOKEN=.*/ANDYS_ADMIN_TOKEN=andys-lab/' .env
docker build -t andys-motors:local ./app
docker compose --profile todo up -d
sleep 40 && docker compose --profile todo ps
for p in 8081 8082 8083 8084 8085 8086; do echo -n "$p: "; curl -s localhost:$p/health; echo; done
ls -l /var/log/andysmotors/
```

Esperado: 8 contenedores `running`/`healthy` y 6 archivos `.log`.

---

## 5. Fase 3 – Stack Prometheus + Grafana (15 min)

```bash
cd ~
git clone https://github.com/Cristobal1203/ADY1103-EFT-AndysMotors-CristobalTapia.git eft
cd ~/eft/monitoreo
cp .env.example .env && sed -i 's/^GRAFANA_PASSWORD=.*/GRAFANA_PASSWORD=Andys.Grafana_2026/' .env
docker compose up -d
sleep 20
curl -s localhost:9090/api/v1/targets | python3 -c "import sys,json;[print(t['labels']['job'],t['labels'].get('plataforma'),t['health']) for t in json.load(sys.stdin)['data']['activeTargets']]"
curl -s localhost:9090/api/v1/rules | python3 -c "import sys,json;d=json.load(sys.stdin);print(sum(len(g['rules']) for g in d['data']['groups']),'reglas cargadas')"
free -h
```

Esperado: **9 targets `up`**, **11 reglas cargadas**, memoria libre > 500 MB.

En tu navegador:
- `http://<IP_PUBLICA>:9090/targets` → **captura `evidencias/01-prometheus-targets.png`**
- `http://<IP_PUBLICA>:3000` (admin / tu clave) → Dashboards → carpeta **Andys Motors - EFT** → deben aparecer los 3.

**Si algo falla:**
| Síntoma | Solución |
|---|---|
| Target DOWN `localhost:8404` | `curl localhost:8404/metrics \| head`; si responde, recarga: `curl -X POST localhost:9090/-/reload` |
| Dashboards sin datos ("No data") en Negocio | Normal sin tráfico. Genera tráfico 2 min: `cd ~/ADY1103-Activities/Casos/AndysMotors/demo && python3 scripts/generar_trafico.py --help` |
| Error en reglas | `docker logs prometheus 2>&1 \| grep -i err` |
| Cambiaste un archivo del repo | `cd ~/eft && git pull && cd monitoreo && docker compose restart prometheus grafana` |

---

## 6. Fase 4 – Logs a CloudWatch (10 min)

En la EC2:

```bash
sudo dnf install -y amazon-cloudwatch-agent
sudo cp ~/eft/cloudwatch/amazon-cloudwatch-agent.json /opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json
sudo /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl -a fetch-config -m ec2 \
  -c file:/opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json -s
sudo /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl -a status
```

Verifica en consola: **CloudWatch → Grupos de registros → `/andysmotors/plataformas`** → 6 streams (web, stock, agenda, crm, pagos, gateway). **Captura `evidencias/02-log-group-streams.png`** (primer eslabón de la trazabilidad).

---

## 7. Fase 5 – Métricas personalizadas, SNS, alarmas, dashboard y tags (10 min)

1. Abre **CloudShell** (us-east-1) → **Actions → Upload file** → sube `crear_observabilidad_aws.sh` y `dashboard_cloudwatch.json` (desde `EFT/cloudwatch/`).
2. Ejecuta:
   ```bash
   bash crear_observabilidad_aws.sh cristo.tapiap@duocuc.cl
   ```
3. **Confirma la suscripción** en el correo ("AWS Notification - Subscription Confirmation"). Sin esto no hay evidencia de notificación.
4. Verifica:
   ```bash
   aws logs describe-metric-filters --log-group-name /andysmotors/plataformas --query 'metricFilters[].filterName'
   aws cloudwatch describe-alarms --alarm-name-prefix AM-EFT --query 'MetricAlarms[].[AlarmName,StateValue]' --output table
   aws sns list-subscriptions --query 'Subscriptions[?contains(TopicArn,`soporte-eft`)].SubscriptionArn'
   ```
   La suscripción NO debe decir `PendingConfirmation`.

**Capturas para la trazabilidad (ítem 14, 18 %):**
| # | Captura | Dónde |
|---|---|---|
| 03 | Filtro métrico `AgendamientosDescartados` con su patrón | Log group → pestaña *Filtros de métricas* |
| 04 | Configuración de la alarma AM-EFT-Agenda-Descartados (métrica, umbral, acción SNS) | CloudWatch → Alarmas |
| 05 | Tópico SNS con suscripción **Confirmada** | SNS → Temas |
| 13 | Tags | Resource Groups & Tag Editor → buscar `Proyecto=andysmotors-observabilidad` |

---

## 8. Fase 6 – Corrida de prueba (31 min) con `--velocidad 12`

Abre **una segunda** conexión Instance Connect:

```bash
cd ~/ADY1103-Activities && git pull
cd Casos/AndysMotors/eft
export ANDYS_ADMIN_TOKEN=andys-lab
python3 scripts/simular_incidente.py --plan
python3 scripts/simular_incidente.py --velocidad 12 --salida ~/prueba/
```

Mientras corre, valida con la tabla de la sección 0 que **cada falla cambia al menos un panel** y que las alarmas pasan a `ALARM`. Anota:
- ¿El umbral de `AM-EFT-Pagos-Rechazos` (≥ 3/min) se alcanza? Si no, bájalo a 2 o 1:
  ```bash
  # en CloudShell, edita el umbral en el script y vuelve a correrlo (es idempotente)
  ```
- ¿Algún panel queda "No data"? Revisa la consulta en Prometheus → Graph.

Al terminar, deja que todo vuelva a verde (~5 min) antes de la corrida oficial.

---

## 9. Fase 7 – Corrida oficial (62 min) y grabación de evidencias

**Antes de empezar:**
- Grafana: rango **Last 90 minutes**, refresh **10s**, los 3 dashboards abiertos en pestañas.
- ScreenToGif instalado (`winget install NickeManarin.ScreenToGif`) o OBS.
- CloudWatch dashboard `AndysMotors-EFT-Incidente` abierto en otra pestaña.

```bash
mkdir -p ~/evidencias
python3 scripts/simular_incidente.py --salida ~/evidencias/
```

**Plan de grabación** (minuto real desde que inicia el script):

| Minuto | Qué grabar / capturar | Archivo |
|---|---|---|
| 0–2 | Los 3 dashboards en verde (estado base) | `20-base-*.png` |
| 11–15 | **GIF Negocio**: línea "guardadas" se separa de "pedidas", % éxito pasa a rojo | `gif-negocio.gif` |
| 12–14 | **Correo SNS** de AM-EFT-Agenda-Descartados + alarma en ALARM + gráfico de la métrica cruzando el umbral | `11-alarma-en-alarm.png`, `12-correo-sns.png`, `06-metrica-cruza-umbral.png` |
| 13 | Logs Insights: `filter mensaje = "agendamiento descartado sin persistir"` mostrando las líneas JSON reales | `07-log-origen.png` |
| 20–24 | **GIF Infraestructura**: p95 sube sobre la línea de 2 s (`db_lenta`) | `gif-infra.gif` |
| 26–30 | Panel p95 proveedor externo + CPU estable (prueba de "no es capacidad") | `promql-2-gateway.png`, `promql-5-cpu.png` |
| 32–34 | Negocio: oportunidades creadas vs. con cliente se separan | `21-crm.png` |
| 35–40 | **GIF Costos**: pérdida CLP/min se dispara, gráfico apilado crece | `gif-costos.gif` |
| 35–40 | Capturas de las 6 consultas PromQL en Prometheus → Graph | `promql-*.png` |
| 43 | Captura de Costos con pérdida acumulada al momento en que el post-mortem recién detectó | `22-costos-hito-1320.png` |
| 48–58 | Infra y Negocio volviendo a verde + correos de OK de SNS | `23-recuperacion.png` |
| 62 | Dashboard CloudWatch completo + 3 dashboards Grafana con todo el incidente | `10-cloudwatch-dashboard.png`, `30-final-*.png` |

GIFs: 15–30 s cada uno, ventana del navegador recortada, < 10 MB (GitHub muestra GIF en el README; videos > 100 MB van como enlace).

**Secuencia de trazabilidad para la defensa (ítem 14):** 07 log JSON → 02 log stream → 03 filtro métrico → 06 métrica cruzando umbral → 04/11 alarma en ALARM → 12 correo. Seis capturas, una diapositiva cada una o un diagrama con las 6.

---

## 10. Fase 8 – Tiempos de detección

Descarga la bitácora a tu PC (desde la EC2: `cat ~/evidencias/bitacora_incidente_*.csv`, copia y pega en `EFT/evidencias/bitacora_incidente.csv`).

Para cada falla: **tiempo de detección = hora del correo SNS (o del primer cambio de color en Grafana) − `hora_real_local` de la fila ON**. Llena la tabla 4.8 del README.

Para escalar al reloj del incidente: tiempo real × 6. Ejemplo: alarma 1 min 40 s después → 10 min de tiempo de incidente, vs. 188 min del post-mortem.

---

## 11. Fase 9 – Completar el README y subir

1. Completa los textos en *cursiva* del `README.md`.
2. Copia capturas y GIFs a `EFT/evidencias/` con los nombres usados en el README.
3. Agrega a la declaración de IA los prompts que uses.
4. Si ajustaste dashboards en la UI: Grafana → dashboard → **Share → Export → Save to file** y reemplaza el JSON en `monitoreo/grafana/dashboards/`.
5. Sube:
   ```powershell
   cd $HOME\Documents\Monitoreo\EFT
   git add .
   git commit -m "Evidencias de la simulación, tiempos de detección e informe final"
   git push
   ```
6. Abre el repo en una ventana **privada** del navegador: debe verse sin login y con los GIFs animados.

---

## 12. Fase 10 – Presentación (PowerPoint, 10–15 min)

Rol: consultor frente al directorio. Lenguaje técnico solo donde se habla de componentes; el resto en pesos y minutos.

| # | Diapositiva | Tiempo | Ítem de la pauta |
|---|---|---|---|
| 1 | Portada | 0:15 | — |
| 2 | "El sábado que perdimos CLP 154,8 M": línea de tiempo, MTTD 3 h 08 min, 0 alertas | 1:00 | 12 |
| 3 | Por qué no lo vimos: CPU 46 %, health checks 200, agenda 0 % | 1:00 | 11 |
| 4 | Arquitectura propuesta (diagrama) y por qué cada pieza | 1:30 | 11 |
| 5 | Umbrales = SLO/SLA del negocio (tabla semáforo) | 1:00 | 10 |
| 6 | **GIF Infraestructura** (db_lenta / gateway_lento) | 1:00 | 13 |
| 7 | **GIF Negocio** (agendas fantasma) | 1:00 | 13 |
| 8–9 | **Trazabilidad**: log → filtro → métrica → alarma → correo, con horas | 2:00 | **14 (18 %)** |
| 10 | Tiempos de detección: tabla bitácora vs. 3 h 08 min | 1:00 | 10 |
| 11 | **GIF Costos y Pérdidas**: CLP/min vs. CLP 0,87/min | 1:00 | 15 |
| 12 | FinOps: tags + costo anual CLP 460 mil vs. CLP 124 M evitables por incidente | 1:30 | 16 |
| 13 | Recomendación y próximos pasos (AC-8 a AC-10) | 0:45 | 12 |

Frases clave:
- "La CPU nunca pasó del 46 %. La métrica que importaba era *agendamientos confirmados*, y estaba plana."
- "Observar nos cuesta 87 centavos por minuto. Durante el incidente perdíamos 557 mil pesos por minuto."
- "Con esta solución, la alarma llega al correo de soporte en X minutos; el post-mortem tardó 188."

Ensaya con cronómetro dos veces; apunta a 12–13 min.

---

## 13. Fase 11 – Limpieza (después de tener todo)

```bash
# EC2
cd ~/ADY1103-Activities/Casos/AndysMotors/demo && ./scripts/escenario.sh apagar-todo
docker compose --profile todo down
cd ~/eft/monitoreo && docker compose down
```
```bash
# CloudShell
aws cloudwatch delete-alarms --alarm-names AM-EFT-Agenda-Descartados AM-EFT-CRM-Huerfanas AM-EFT-Pagos-Rechazos AM-EFT-Pagos-Latencia
aws cloudwatch delete-dashboards --dashboard-names AndysMotors-EFT-Incidente
aws sns delete-topic --topic-arn $(aws sns list-topics --query "Topics[?contains(TopicArn,'soporte-eft')].TopicArn" --output text)
aws logs delete-log-group --log-group-name /andysmotors/plataformas
```
Luego **termina** la instancia `andys-motors-eft` (no solo detener).

---

## Checklist final

- [ ] Repo público, se ve desde ventana privada
- [ ] Declaración de IA al inicio del README con herramienta, propósito y prompts
- [ ] README con las 5 secciones + tabla de SLA/SLO afectados
- [ ] prometheus.yml y demás configs comentados, sin claves (`.env` fuera del repo)
- [ ] ≥ 3 PromQL de infraestructura con captura
- [ ] Dashboard unificado CloudWatch con logs procesados (Logs Insights)
- [ ] Alarma en ALARM + correo SNS recibido
- [ ] Tags en EC2, EBS, SG, Log Group, SNS, alarmas y dashboard
- [ ] Proyección financiera con datos del post-mortem
- [ ] 3 GIFs (Infra, Negocio, Costos) reaccionando + bitácora CSV
- [ ] Tabla de tiempos de detección
- [ ] PowerPoint ensayado en 10–15 min, sin abrir AWS
