# Versión 1 en Terraform (Lab 06 · semana 11)

El mismo servidor de [`../servidor.yaml`](../servidor.yaml), escrito en Terraform: un **grupo de seguridad** y una **instancia** que instala Docker, clona el repositorio y levanta la aplicación de [`app/`](../../app/). Se levanta, se destruye y se recrea con un comando.

| Archivo | Qué contiene |
|---|---|
| [`versions.tf`](versions.tf) | Versión de Terraform y del proveedor de AWS. Backend S3 comentado para trabajo en equipo |
| [`variables.tf`](variables.tf) | Región, equipo, repositorio, rama, tipo de instancia (limitado a tipos pequeños) y Jenkins opcional (`instalar_jenkins`, `ip_admin`) |
| [`main.tf`](main.tf) | Proveedor, imagen Amazon Linux 2023, grupo de seguridad (solo puerto 80) e instancia |
| [`outputs.tf`](outputs.tf) | `url`, `instancia_id` y el comando para ver el log de arranque |
| [`terraform.tfvars.example`](terraform.tfvars.example) | Plantilla de valores. Se copia como `terraform.tfvars`, que no se sube a Git |

## Por qué dos herramientas de IaC en el proyecto

| | CloudFormation ([`main.yaml`](../main.yaml)) | Terraform (esta carpeta) |
|---|---|---|
| Qué crea | La versión final serverless | La versión 1 (servidor con Docker) |
| Estado | Lo guarda AWS (el stack) | Archivo `terraform.tfstate`, fuera de Git |
| Por qué | Todo es AWS y el curso exige `aws cloudformation deploy` como único comando | Lab 06; el mismo código sirve con otros proveedores |

Detalle en la decisión ADR-12 de [`docs/decisiones.md`](../../docs/decisiones.md).

## Pasos

Las credenciales van en `~/.aws/credentials` (Learner Lab → *AWS Details* → *AWS CLI: Show*), **nunca** en los `.tf`. Si aparece `ExpiredToken`, se copian de nuevo.

```bash
cd iac/terraform
cp terraform.tfvars.example terraform.tfvars      # y completar equipo y repo_url (su fork, público)
terraform init
terraform fmt -check && terraform validate
terraform plan        # leer: Plan: 2 to add, 0 to change, 0 to destroy
terraform apply
terraform output url  # responde a los 2-3 minutos
```

### Con Jenkins en la misma instancia (Lab 05)

Agregar a `terraform.tfvars`:

```hcl
tipo_instancia   = "t3.small"           # Jenkins no cabe en 1 GB de memoria
instalar_jenkins = true
ip_admin         = "181.50.10.20/32"    # la IP pública de su navegador (https://checkip.amazonaws.com)
```

El arranque instala además Java 21, Jenkins y pip, agrega Jenkins al grupo `docker`, abre el 8080 **solo para `ip_admin`** y deja la clave inicial en el log de consola (`terraform output jenkins_clave_inicial`). El plan sigue siendo de dos recursos. Configurar el pipeline: [GUIA.md](../../GUIA.md), paso 5.

**Verificar:** el plan crea dos recursos y no destruye ninguno; en la consola de EC2 aparece `gtn-<equipo>-tf`, que nadie creó a mano; la URL muestra la mesa de ayuda.

### Cambiar, destruir y recrear

| Cambio | Qué dice el plan | Por qué |
|---|---|---|
| Tag `Name` → `gtn-<equipo>-tf-v2` | `1 to change` (*update in-place*, `~`) | Los tags se editan sin tocar la instancia |
| `rama` o `repo_url` | `1 to add, 1 to destroy` (*must be replaced*, `-/+`) | Cambia el `user_data` y `user_data_replace_on_change = true` obliga a recrear |
| `tipo_instancia` | `1 to change` | AWS detiene, cambia el tipo y arranca: hay corte de servicio |

```bash
terraform destroy     # todo desaparece
terraform apply       # vuelve idéntico (con otra IP)
```

**Al terminar:** `terraform destroy` y *Stop* a la instancia de trabajo.

## Revisión antes de cada `apply`

Lo haya escrito una persona o un asistente de IA, quien aplica el plan responde por él. La prueba [`tests/test_terraform.py`](../../tests/test_terraform.py) revisa automáticamente los cuatro errores de la actividad de clase:

| Se revisa | En este código |
|---|---|
| Tipo de instancia que dispara el costo (`m5.4xlarge`) | La variable solo acepta `t3.micro`, `t3.small` o `t2.micro` |
| Puerto 22 abierto a `0.0.0.0/0` | Solo se abre el 80; para diagnosticar se usa Session Manager |
| `access_key = "AKIA..."` en el archivo | No hay credenciales: se leen del perfil o del entorno |
| Política IAM con `"Action": "*"` | No se crean políticas IAM |
| Cada `destroy` o `replace` en el plan | Se lee siempre; el reemplazo de la instancia borra la base SQLite del contenedor |

## Estado

`terraform.tfstate` recuerda qué se creó y **puede contener secretos**: está en [`.gitignore`](../../.gitignore) junto con `.terraform/` y `terraform.tfvars`. El archivo `.terraform.lock.hcl` sí se sube, para que todos usen la misma versión del proveedor. Para trabajar en equipo, el estado se mueve a un bucket S3 privado con bloqueo (bloque `backend "s3"` comentado en `versions.tf`).

## Entrega del Lab 06

- Enlace a [`main.tf`](main.tf) en el fork.
- Captura 1: `terraform plan` con «2 to add» → `evidencias/lab06-plan.png`.
- Captura 2: el sitio en la URL del output tras recrearlo → `evidencias/lab06-sitio-recreado.png`.
