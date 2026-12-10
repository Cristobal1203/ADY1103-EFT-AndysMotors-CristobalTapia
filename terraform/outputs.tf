output "instancia_id" {
  value = aws_instance.eft.id
}

output "ip_publica" {
  description = "Cambia si detienes y vuelves a encender la instancia: consulta con terraform refresh + terraform output"
  value       = aws_instance.eft.public_ip
}

output "urls" {
  value = {
    sitio      = "http://${aws_instance.eft.public_ip}"
    grafana    = "http://${aws_instance.eft.public_ip}:3000  (usuario admin)"
    prometheus = "http://${aws_instance.eft.public_ip}:9090/targets"
    haproxy    = "http://${aws_instance.eft.public_ip}:8404/stats"
    dashboard  = "https://${var.region}.console.aws.amazon.com/cloudwatch/home?region=${var.region}#dashboards/dashboard/${aws_cloudwatch_dashboard.incidente.dashboard_name}"
  }
}

output "verificar_instalacion" {
  description = "Ejecutar en EC2 Instance Connect"
  value       = "ls ~/INSTALACION_OK && docker ps --format '{{.Names}}: {{.Status}}' && sudo tail -n 20 /var/log/cloud-init-output.log"
}

output "etiquetar_dashboard" {
  description = "Los dashboards de CloudWatch no aceptan tags desde Terraform"
  value       = "aws cloudwatch tag-resource --region ${var.region} --resource-arn ${aws_cloudwatch_dashboard.incidente.dashboard_arn} --tags Key=Entorno,Value=laboratorio Key=Responsable,Value=equipo-sre Key=CentroDeCostos,Value=cc-100-ti Key=Proyecto,Value=andysmotors-observabilidad Key=Plataforma,Value=transversal"
}

output "sns_topic" {
  value = aws_sns_topic.soporte.arn
}
