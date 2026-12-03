terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Estado local para el laboratorio. En equipo, el estado vive en un bucket S3 privado
  # y con bloqueo; descomentar y crear el bucket antes de "terraform init":
  # backend "s3" {
  #   bucket       = "gtn-<equipo>-tfstate"
  #   key          = "soporte-ti/v1.tfstate"
  #   region       = "us-east-1"
  #   encrypt      = true
  #   use_lockfile = true
  # }
}
