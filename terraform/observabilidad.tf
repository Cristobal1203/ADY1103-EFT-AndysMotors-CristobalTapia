# ---------------------------------------------------------------------------
# AWS: logs centralizados (AC-4), métricas personalizadas + alarmas + SNS (AC-5)
# y dashboard unificado. Todo etiquetado por default_tags (AC-6).
# ---------------------------------------------------------------------------

# --- Log Group: lo crea Terraform (con retención y tags) antes que el agente --
resource "aws_cloudwatch_log_group" "plataformas" {
  name              = local.log_group
  retention_in_days = var.retencion_logs_dias
}

# --- Filtros métricos: evento de log -> métrica personalizada ----------------
# Solo cuentan eventos posteriores a su creación: existen antes de la simulación.
locals {
  filtros = {
    AgendamientosDescartados = "{ ($.servicio = \"agenda\") && ($.mensaje = \"agendamiento descartado sin persistir\") }"
    OportunidadesHuerfanas   = "{ ($.servicio = \"crm\") && ($.mensaje = \"oportunidad creada sin cliente asociado\") }"
    PagosRechazados          = "{ ($.servicio = \"pagos\") && ($.mensaje = \"peticion atendida\") && ($.status = 402) }"
    ErroresAplicacion        = "{ $.nivel = \"error\" }"
  }
}

resource "aws_cloudwatch_log_metric_filter" "contadores" {
  for_each       = local.filtros
  name           = each.key
  log_group_name = aws_cloudwatch_log_group.plataformas.name
  pattern        = each.value
  metric_transformation {
    name          = each.key
    namespace     = local.ns_negocio
    value         = "1"
    default_value = "0" # publica 0 cuando no hay eventos: la alarma vuelve a OK
  }
}

# Latencia: valor = duracion_ms del log; sin default (un 0 bajaría el promedio)
resource "aws_cloudwatch_log_metric_filter" "latencia_pagos" {
  name           = "LatenciaPagosMs"
  log_group_name = aws_cloudwatch_log_group.plataformas.name
  pattern        = "{ ($.servicio = \"pagos\") && ($.mensaje = \"peticion atendida\") }"
  metric_transformation {
    name      = "LatenciaPagosMs"
    namespace = local.ns_negocio
    value     = "$.duracion_ms"
    unit      = "Milliseconds"
  }
}

# --- SNS: notificación automática a soporte ------------------------------------
resource "aws_sns_topic" "soporte" {
  name = "andysmotors-soporte-eft"
}

# Queda "PendingConfirmation" hasta que confirmes desde el correo
resource "aws_sns_topic_subscription" "correo" {
  topic_arn = aws_sns_topic.soporte.arn
  protocol  = "email"
  endpoint  = var.correo_alertas
}

# --- Alarmas: umbrales fundamentados en SLO/SLA y parámetros del post-mortem ---
locals {
  alarmas = {
    "AM-EFT-Agenda-Descartados" = {
      metrica = "AgendamientosDescartados", estadistica = "Sum", evaluaciones = 1, umbral = 1
      desc    = "CRITICA (AC-5): Agenda responde 201 sin guardar. SLO exito 99 %. Cada evento = CLP 279.720 esperados"
    }
    "AM-EFT-CRM-Huerfanas" = {
      metrica = "OportunidadesHuerfanas", estadistica = "Sum", evaluaciones = 1, umbral = 1
      desc    = "Oportunidades sin cliente asociado. Cada evento = CLP 186.480 esperados"
    }
    "AM-EFT-Pagos-Rechazos" = {
      metrica = "PagosRechazados", estadistica = "Sum", evaluaciones = 2, umbral = 10
      desc    = "Rechazos del proveedor sostenidos: >=10/min (~3x la tasa normal de 4 % con ~80 pagos/min)"
    }
    "AM-EFT-Pagos-Latencia" = {
      metrica = "LatenciaPagosMs", estadistica = "Average", evaluaciones = 2, umbral = 2000
      desc    = "Latencia promedio de Pagos >= 2 s (SLO p95 <= 2 s, SLA <= 3 s)"
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "negocio" {
  for_each            = local.alarmas
  alarm_name          = each.key
  alarm_description   = each.value.desc
  namespace           = local.ns_negocio
  metric_name         = each.value.metrica
  statistic           = each.value.estadistica
  period              = 60 # 1 min: MTTD objetivo < 5 min
  evaluation_periods  = each.value.evaluaciones
  datapoints_to_alarm = each.value.evaluaciones
  threshold           = each.value.umbral
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.soporte.arn]
  ok_actions          = [aws_sns_topic.soporte.arn] # también avisa la recuperación

  depends_on = [aws_cloudwatch_log_metric_filter.contadores, aws_cloudwatch_log_metric_filter.latencia_pagos]
}

# --- Dashboard unificado del incidente ---------------------------------------
# aws_cloudwatch_dashboard no admite tags en Terraform: se etiqueta con el
# comando del output "etiquetar_dashboard".
resource "aws_cloudwatch_dashboard" "incidente" {
  dashboard_name = "AndysMotors-EFT-Incidente"
  dashboard_body = replace(replace(replace(
    file("${local.raiz_repo}/cloudwatch/dashboard_cloudwatch.json"),
    "__REGION__", var.region),
    "__INSTANCIA__", aws_instance.eft.id),
    "__ALARMA__", aws_cloudwatch_metric_alarm.negocio["AM-EFT-Agenda-Descartados"].arn)
}
