# Un solo Security Group: el sitio es público, el monitoreo solo para admin_cidr.
resource "aws_security_group" "eft" {
  name        = "${var.nombre}-sg"
  description = "Andys Motors EFT: sitio publico y monitoreo restringido"
  vpc_id      = data.aws_vpc.default.id
  tags        = { Name = "${var.nombre}-sg" }
}

# 22 abierto porque EC2 Instance Connect (consola web) conecta desde rangos de AWS
resource "aws_vpc_security_group_ingress_rule" "ssh" {
  security_group_id = aws_security_group.eft.id
  description       = "EC2 Instance Connect"
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 22
  to_port           = 22
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_ingress_rule" "http" {
  security_group_id = aws_security_group.eft.id
  description       = "Sitio publico de Andys Motors (HAProxy)"
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
}

# Grafana, Prometheus y HAProxy stats: solo desde tu IP
resource "aws_vpc_security_group_ingress_rule" "monitoreo" {
  for_each          = { grafana = 3000, prometheus = 9090, haproxy-stats = 8404 }
  security_group_id = aws_security_group.eft.id
  description       = "${each.key} solo para administracion"
  cidr_ipv4         = var.admin_cidr
  from_port         = each.value
  to_port           = each.value
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "salida" {
  security_group_id = aws_security_group.eft.id
  description       = "Paquetes, imagenes Docker, GitHub y APIs de AWS"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
