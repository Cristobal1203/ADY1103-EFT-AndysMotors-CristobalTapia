# ---------------------------------------------------------------------------
# Una sola EC2 con todo: entorno del caso (8 contenedores) + monitoreo (3) +
# CloudWatch Agent. Es la arquitectura sugerida en eft/README.md.
# ---------------------------------------------------------------------------
resource "aws_instance" "eft" {
  ami                         = data.aws_ami.al2023.id
  instance_type               = var.tipo_instancia
  subnet_id                   = data.aws_subnets.default_1a.ids[0]
  vpc_security_group_ids      = [aws_security_group.eft.id]
  iam_instance_profile        = data.aws_iam_instance_profile.lab.name # CloudWatch Logs y métricas
  key_name                    = "vockey"
  associate_public_ip_address = true

  user_data = templatefile("${path.module}/templates/user_data.sh.tftpl", {
    region           = var.region
    repo_eft         = var.repo_eft_url
    db_password      = var.db_password
    admin_token      = var.admin_token
    grafana_password = var.grafana_password
  })
  user_data_replace_on_change = true

  root_block_device {
    volume_size           = var.disco_gb
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
    tags                  = merge(local.tags_finops, { Name = "${var.nombre}-disco" }) # EBS también se costea
  }

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required" # IMDSv2
  }

  # El Log Group (con retención y tags) debe existir antes de que arranque el agente
  depends_on = [aws_cloudwatch_log_group.plataformas]

  tags = { Name = var.nombre }
}
