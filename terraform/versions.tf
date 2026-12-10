terraform {
  # Misma restricción que el infra/ del caso: Terraform 1.5+ y proveedor AWS 5.x fijo
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.70"
    }
  }
}
