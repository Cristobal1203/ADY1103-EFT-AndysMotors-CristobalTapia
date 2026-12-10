variable "region" {
  description = "Región del Learner Lab"
  type        = string
  default     = "us-east-1"
}

variable "perfil_aws" {
  description = "Perfil de ~/.aws/credentials con las credenciales del Learner Lab"
  type        = string
  default     = "default"
}

variable "nombre" {
  description = "Prefijo de los recursos"
  type        = string
  default     = "andys-motors-eft"
}

variable "tipo_instancia" {
  description = "8 contenedores del caso + Prometheus, Grafana y node_exporter = 11. t3.small se queda sin RAM en la simulación"
  type        = string
  default     = "t3.medium"
}

variable "disco_gb" {
  description = "Disco raíz: imágenes Docker + TSDB de Prometheus (retención 2 GB)"
  type        = number
  default     = 30
}

variable "admin_cidr" {
  description = "Tu IP pública /32 para Grafana, Prometheus y HAProxy stats. En PowerShell: (Invoke-RestMethod ifconfig.me) + '/32'"
  type        = string
  validation {
    condition     = can(cidrhost(var.admin_cidr, 0))
    error_message = "admin_cidr debe ser un CIDR válido, por ejemplo 200.83.12.45/32."
  }
}

variable "correo_alertas" {
  description = "Correo de soporte que recibe las notificaciones SNS (confirmar la suscripción)"
  type        = string
}

variable "grafana_password" {
  description = "Clave del usuario admin de Grafana"
  type        = string
  sensitive   = true
  validation {
    condition     = can(regex("^[A-Za-z0-9_.~-]{12,}$", var.grafana_password))
    error_message = "Mínimo 12 caracteres: letras, números, _ . ~ -"
  }
}

variable "db_password" {
  description = "Clave del PostgreSQL del caso"
  type        = string
  sensitive   = true
  validation {
    condition     = can(regex("^[A-Za-z0-9_.~-]{12,41}$", var.db_password))
    error_message = "Entre 12 y 41 caracteres: letras, números, _ . ~ -"
  }
}

variable "admin_token" {
  description = "Token del panel de fallas. simular_incidente.py usa andys-lab por defecto"
  type        = string
  sensitive   = true
  default     = "andys-lab"
}

variable "retencion_logs_dias" {
  description = "Retención del Log Group. Un grupo sin expiración es un hallazgo de costo (EP4)"
  type        = number
  default     = 30
}

variable "repo_eft_url" {
  description = "Tu repositorio PUBLICO de la EFT. La EC2 lo clona para obtener prometheus.yml, dashboards y config del agente"
  type        = string
  default     = "https://github.com/Cristobal1203/ADY1103-EFT-AndysMotors-CristobalTapia.git"
}
