#!/usr/bin/env bash
# =============================================================================
# EFT ADY1103 - Andys Motors - Observabilidad en AWS (AC-4, AC-5, AC-6)
# Crea: filtros metricos -> metricas personalizadas (AndysMotors/Negocio),
#       topico SNS + correo, 4 alarmas, dashboard unificado y etiquetas FinOps.
# Ejecutar en CloudShell (us-east-1) DESPUES de que el CloudWatch Agent ya creo
# el Log Group. Idempotente: se puede volver a correr.
#   bash crear_observabilidad_aws.sh tu.correo@duocuc.cl
# =============================================================================
set -euo pipefail
CORREO="${1:?Uso: bash crear_observabilidad_aws.sh <correo>}"
R=us-east-1
LG=/andysmotors/plataformas
NS=AndysMotors/Negocio
ACC=$(aws sts get-caller-identity --query Account --output text)
INSTANCIA=$(aws ec2 describe-instances --region $R --filters "Name=tag:Name,Values=andys-motors-eft" "Name=instance-state-name,Values=running" --query 'Reservations[0].Instances[0].InstanceId' --output text)
echo "Cuenta $ACC | Instancia $INSTANCIA"

# Taxonomia FinOps heredada de la EP4 (5 claves obligatorias)
TAGS_KV="Entorno=laboratorio,Responsable=equipo-sre,CentroDeCostos=cc-100-ti,Proyecto=andysmotors-observabilidad,Plataforma=transversal"
TAGS_LIST="Key=Entorno,Value=laboratorio Key=Responsable,Value=equipo-sre Key=CentroDeCostos,Value=cc-100-ti Key=Proyecto,Value=andysmotors-observabilidad Key=Plataforma,Value=transversal"

# --- 1. Log Group: retencion (un grupo sin expiracion es un hallazgo de costo) -
aws logs put-retention-policy --region $R --log-group-name $LG --retention-in-days 30
aws logs tag-resource --region $R --resource-arn "arn:aws:logs:$R:$ACC:log-group:$LG" --tags "$TAGS_KV"

# --- 2. Filtros metricos: un evento de log -> una metrica personalizada --------
filtro () { # nombre patron valor [unidad]
  aws logs put-metric-filter --region $R --log-group-name $LG --filter-name "$1" --filter-pattern "$2" \
    --metric-transformations "metricName=$1,metricNamespace=$NS,metricValue=$3,defaultValue=0${4:+,unit=$4}"
  echo "filtro $1 OK"; }
filtro AgendamientosDescartados '{ ($.servicio = "agenda") && ($.mensaje = "agendamiento descartado sin persistir") }' 1
filtro OportunidadesHuerfanas   '{ ($.servicio = "crm") && ($.mensaje = "oportunidad creada sin cliente asociado") }' 1
filtro PagosRechazados          '{ ($.servicio = "pagos") && ($.mensaje = "peticion atendida") && ($.status = 402) }' 1
filtro ErroresAplicacion        '{ $.nivel = "error" }' 1
# Latencia: sin defaultValue (un 0 artificial bajaria el promedio)
aws logs put-metric-filter --region $R --log-group-name $LG --filter-name LatenciaPagosMs \
  --filter-pattern '{ ($.servicio = "pagos") && ($.mensaje = "peticion atendida") }' \
  --metric-transformations "metricName=LatenciaPagosMs,metricNamespace=$NS,metricValue=\$.duracion_ms,unit=Milliseconds"

# --- 3. SNS: topico de soporte + suscripcion por correo ------------------------
TOPIC=$(aws sns create-topic --region $R --name andysmotors-soporte-eft --tags $TAGS_LIST --query TopicArn --output text)
aws sns subscribe --region $R --topic-arn "$TOPIC" --protocol email --notification-endpoint "$CORREO" >/dev/null
echo ">>> Confirma la suscripcion en tu correo ANTES de simular. Topico: $TOPIC"

# --- 4. Alarmas (umbrales justificados con los SLO del post-mortem) -----------
alarma () { # nombre metrica estadistica periodo evaluaciones datapoints umbral descripcion
  aws cloudwatch put-metric-alarm --region $R --alarm-name "$1" --alarm-description "$8" \
    --namespace $NS --metric-name "$2" --statistic "$3" --period "$4" \
    --evaluation-periods "$5" --datapoints-to-alarm "$6" --threshold "$7" \
    --comparison-operator GreaterThanOrEqualToThreshold --treat-missing-data notBreaching \
    --alarm-actions "$TOPIC" --ok-actions "$TOPIC" --tags $TAGS_LIST
  echo "alarma $1 OK"; }
# AC-5 (critica): un agendamiento descartado es una visita fantasma de CLP 279.720. SLO 99 %: tolerancia ~0.
alarma AM-EFT-Agenda-Descartados  AgendamientosDescartados Sum     60 1 1 1    "CRITICA: Agenda responde 201 sin guardar. Cada evento = CLP 279.720 esperados"
alarma AM-EFT-CRM-Huerfanas       OportunidadesHuerfanas   Sum     60 1 1 1    "Oportunidades sin cliente asociado. Cada evento = CLP 186.480 esperados"
alarma AM-EFT-Pagos-Rechazos      PagosRechazados          Sum     60 2 2 3    "Rechazos del proveedor sobre lo normal (4 %). Calibrar con la corrida de prueba"
alarma AM-EFT-Pagos-Latencia      LatenciaPagosMs          Average 60 2 2 2000 "Latencia promedio de Pagos >= 2 s (SLO p95 <= 2 s, SLA <= 3 s)"

# --- 5. Dashboard unificado ----------------------------------------------------
sed -e "s#__REGION__#$R#g" -e "s#__INSTANCIA__#$INSTANCIA#g" -e "s#__ALARMA__#arn:aws:cloudwatch:$R:$ACC:alarm:AM-EFT-Agenda-Descartados#g" \
  dashboard_cloudwatch.json > /tmp/dash.json
aws cloudwatch put-dashboard --region $R --dashboard-name AndysMotors-EFT-Incidente --dashboard-body file:///tmp/dash.json
aws cloudwatch tag-resource --region $R --resource-arn "arn:aws:cloudwatch::$ACC:dashboard/AndysMotors-EFT-Incidente" --tags $TAGS_LIST

# --- 6. Etiquetas de la instancia, su volumen y su grupo de seguridad ----------
VOL=$(aws ec2 describe-instances --region $R --instance-ids $INSTANCIA --query 'Reservations[0].Instances[0].BlockDeviceMappings[].Ebs.VolumeId' --output text)
SG=$(aws ec2 describe-instances --region $R --instance-ids $INSTANCIA --query 'Reservations[0].Instances[0].SecurityGroups[].GroupId' --output text)
aws ec2 create-tags --region $R --resources $INSTANCIA $VOL $SG --tags $TAGS_LIST
echo "Listo. Verifica con: aws resourcegroupstaggingapi get-resources --region $R --tag-filters Key=Proyecto,Values=andysmotors-observabilidad --query 'ResourceTagMappingList[].ResourceARN'"
