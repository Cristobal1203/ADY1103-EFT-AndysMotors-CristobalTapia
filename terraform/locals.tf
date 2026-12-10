locals {
  # Taxonomía FinOps (EP4): mismas claves y valores permitidos que auditar_etiquetas.sh
  tags_finops = {
    Entorno        = "laboratorio"
    Responsable    = "equipo-sre"
    CentroDeCostos = "cc-100-ti"
    Proyecto       = "andysmotors-observabilidad"
    Plataforma     = "transversal"
    Asignatura     = "ADY1103"
    Gestionado     = "Terraform"
  }

  log_group  = "/andysmotors/plataformas"
  ns_negocio = "AndysMotors/Negocio"

  # Raíz del repositorio EFT (para leer cloudwatch/dashboard_cloudwatch.json)
  raiz_repo = "${path.module}/.."
}
