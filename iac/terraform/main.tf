# Version 1 del proyecto (servidor propio con Docker) escrita en Terraform.
# Es el equivalente de iac/servidor.yaml (CloudFormation) para el Lab 06 de la semana 11:
# un grupo de seguridad y una instancia que instala Docker, clona el repo y levanta la app.
#
#   cd iac/terraform
#   terraform init && terraform fmt -check && terraform validate
#   terraform plan        # debe decir: Plan: 2 to add, 0 to change, 0 to destroy
#   terraform apply
#   terraform output url
#   terraform destroy     # al terminar
#
# Las credenciales NO van aqui: se leen de ~/.aws/credentials o de las variables de entorno.

provider "aws" {
  region = var.region # la region es una variable: cambiarla es revisar y aplicar un plan

  # Tags obligatorios del curso en todos los recursos, sin repetirlos en cada uno
  default_tags {
    tags = {
      Curso    = "GTN-2026-2"
      Equipo   = var.equipo
      Proyecto = var.proyecto
      Ambiente = var.ambiente
      Creado   = "terraform"
    }
  }
}

# Amazon Linux 2023 mas reciente, la misma imagen que usa iac/servidor.yaml
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# ----------------------------------------------------------------- RED
# VPC por defecto. Se abre el 80 (pagina y API) y, solo si se instala Jenkins, el 8080
# unicamente para la IP de quien lo administra. No se abre SSH (22): para diagnosticar
# se usa Session Manager o el log de consola.
resource "aws_security_group" "web" {
  name        = "gtn-${var.equipo}-tf"
  description = "Mesa de Soporte TI v1 (Terraform) - HTTP y Jenkins opcional"

  ingress {
    description = "Pagina web y API"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Jenkins (Lab 05): nunca abierto a todo internet, solo a var.ip_admin
  dynamic "ingress" {
    for_each = var.instalar_jenkins && var.ip_admin != "" ? [var.ip_admin] : []
    content {
      description = "Jenkins, solo para quien lo administra"
      from_port   = 8080
      to_port     = 8080
      protocol    = "tcp"
      cidr_blocks = [ingress.value]
    }
  }

  egress {
    description = "Salida para instalar Docker y clonar el repositorio"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "gtn-${var.equipo}-tf" }
}

# ------------------------------------------------------------- COMPUTO
resource "aws_instance" "web" {
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = var.tipo_instancia
  vpc_security_group_ids = [aws_security_group.web.id]
  iam_instance_profile   = var.perfil_instancia != "" ? var.perfil_instancia : null

  # Solo IMDSv2: evita que una peticion falsificada lea las credenciales de la instancia
  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_size           = var.instalar_jenkins ? 16 : 8 # Jenkins y sus imagenes necesitan espacio
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
  }

  # Mismo arranque que servidor.yaml. Si cambia este script, la instancia se reemplaza
  # (no se edita en caliente): asi el servidor siempre es igual a lo que dice el codigo.
  user_data_replace_on_change = true
  user_data                   = <<-EOF
    #!/bin/bash
    set -euxo pipefail
    dnf install -y docker git
    systemctl enable --now docker
    git clone --depth 1 --branch '${var.rama}' '${var.repo_url}' /opt/soporte-ti
    cd /opt/soporte-ti
    docker build -f app/Dockerfile -t soporte-ti .
    docker run -d --name soporte-ti --restart unless-stopped -p 80:8080 -v soporte-datos:/data soporte-ti
    echo "Mesa de Soporte TI v1 (Terraform) en marcha"
    %{if var.instalar_jenkins~}
    # ---- Jenkins (Lab 05). Va despues de la app: si algo falla aqui, la pagina sigue arriba
    dnf install -y java-21-amazon-corretto-headless python3-pip
    curl -fsSL -o /etc/yum.repos.d/jenkins.repo https://pkg.jenkins.io/rpm-stable/jenkins.repo
    dnf install -y jenkins
    usermod -aG docker jenkins
    systemctl enable --now jenkins
    for i in $(seq 1 60); do [ -f /var/lib/jenkins/secrets/initialAdminPassword ] && break; sleep 5; done
    echo "JENKINS_CLAVE_INICIAL=$(cat /var/lib/jenkins/secrets/initialAdminPassword)" > /dev/console
    %{endif~}
  EOF

  tags = { Name = "gtn-${var.equipo}-tf" }
}
