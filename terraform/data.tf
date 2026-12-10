# Recursos que YA existen en el Learner Lab (no se puede crear IAM: se usa LabInstanceProfile)
data "aws_caller_identity" "actual" {}

data "aws_iam_instance_profile" "lab" {
  name = "LabInstanceProfile"
}

# VPC por defecto: sin NAT Gateway ni costo extra
data "aws_vpc" "default" {
  default = true
}

# Subred por defecto de us-east-1a (algunas zonas como us-east-1e no ofrecen t3)
data "aws_subnets" "default_1a" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
  filter {
    name   = "availability-zone"
    values = ["${var.region}a"]
  }
  filter {
    name   = "default-for-az"
    values = ["true"]
  }
}

# Amazon Linux 2023 más reciente (trae AWS CLI v2 para bajar la config desde S3)
data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-kernel-6.1-x86_64"]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}
