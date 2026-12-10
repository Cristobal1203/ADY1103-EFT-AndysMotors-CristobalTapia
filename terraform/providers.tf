# Credenciales temporales del Learner Lab: se leen de ~/.aws/credentials (perfil
# var.perfil_aws). Nunca se escriben en un .tf.
provider "aws" {
  region  = var.region
  profile = var.perfil_aws

  # Taxonomía FinOps de la EP4 (AC-6): las 5 claves obligatorias se aplican a
  # TODOS los recursos que admiten etiquetas, sin repetirlas en cada bloque.
  default_tags {
    tags = local.tags_finops
  }
}
