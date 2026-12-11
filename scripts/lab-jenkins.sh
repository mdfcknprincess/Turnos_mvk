#!/usr/bin/env bash
# Labs 05 y 06 en un paso, desde CloudShell: crea con Terraform el servidor de la version 1 con
# Jenkins ya configurado.
#
# Uso: ./scripts/lab-jenkins.sh <equipo> <ip-de-su-navegador> [rama]     crear o actualizar
#      ./scripts/lab-jenkins.sh <equipo> clave                          ver usuario y clave de Jenkins
#      ./scripts/lab-jenkins.sh <equipo> destruir                       borrar el servidor
# La IP es la que muestra https://checkip.amazonaws.com en SU navegador: solo ella podra abrir Jenkins.
set -euo pipefail
cd "$(dirname "$0")/../iac/terraform"
EQUIPO="${1:?Uso: lab-jenkins.sh <equipo> <ip|clave|destruir> [rama]}"
ACCION="${2:?Falta la IP de su navegador (https://checkip.amazonaws.com)}"
VERSION=1.9.8

# El proveedor de AWS no cabe en el 1 GB de la carpeta de inicio de CloudShell: va en /tmp.
# El estado (terraform.tfstate) si queda en esta carpeta, que se conserva entre sesiones.
export TF_DATA_DIR=/tmp/gtn-terraform PATH="/tmp/gtn-bin:$PATH" TF_IN_AUTOMATION=1
if ! command -v terraform >/dev/null; then
  mkdir -p /tmp/gtn-bin
  curl -fsSL -o /tmp/tf.zip "https://releases.hashicorp.com/terraform/${VERSION}/terraform_${VERSION}_linux_amd64.zip"
  python3 -c "import zipfile; zipfile.ZipFile('/tmp/tf.zip').extract('terraform', '/tmp/gtn-bin')"
  chmod +x /tmp/gtn-bin/terraform && rm /tmp/tf.zip
fi
terraform init -input=false > /tmp/gtn-init.log || { cat /tmp/gtn-init.log; exit 1; }

case "$ACCION" in
  clave)
    aws ec2 get-console-output --instance-id "$(terraform output -raw instancia_id)" --latest --output text \
      | grep -a -o 'JENKINS_CLAVE_INICIAL usuario.*' | tail -1 || echo "Todavia no aparece: espere un par de minutos y repita."
    terraform output -raw jenkins_url; echo
    exit ;;
  destruir) terraform destroy -auto-approve; exit ;;
esac

[[ "$ACCION" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "'$ACCION' no es una IP como 181.50.10.20"; exit 1; }
cat > terraform.tfvars <<EOF
equipo           = "$EQUIPO"
repo_url         = "https://github.com/mdfcknprincess/Turnos_mvk.git"
rama             = "${3:-main}"
perfil_instancia = "LabInstanceProfile"
tipo_instancia   = "t3.small"
instalar_jenkins = true
ip_admin         = "$ACCION/32"
EOF
terraform validate
terraform plan -input=false -out=/tmp/gtn.tfplan
read -r -p "Revise el plan. Escriba si para aplicarlo: " OK
[[ "$OK" == si ]] || { echo "No se aplico nada."; exit 0; }
terraform apply -input=false /tmp/gtn.tfplan
echo
echo "La pagina responde en unos 4 minutos y Jenkins en unos 8."
echo "Usuario y clave: ./scripts/lab-jenkins.sh $EQUIPO clave"
