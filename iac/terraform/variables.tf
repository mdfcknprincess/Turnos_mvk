variable "region" {
  description = "Region de AWS donde vive el entorno"
  type        = string
  default     = "us-east-1"
}

variable "equipo" {
  description = "Nombre del equipo (minusculas, sin espacios)"
  type        = string
  default     = "equipo"

  validation {
    condition     = can(regex("^[a-z0-9-]{2,20}$", var.equipo))
    error_message = "Solo minusculas, numeros y guiones (2 a 20 caracteres)."
  }
}

variable "proyecto" {
  description = "Numero del enunciado"
  type        = string
  default     = "10"
}

variable "ambiente" {
  description = "lab, dev o prod"
  type        = string
  default     = "lab"

  validation {
    condition     = contains(["lab", "dev", "prod"], var.ambiente)
    error_message = "Debe ser lab, dev o prod."
  }
}

variable "repo_url" {
  description = "URL https del repositorio PUBLICO (su fork), por ejemplo https://github.com/usuario/repo.git"
  type        = string

  validation {
    condition     = can(regex("^https://[A-Za-z0-9._~:/@%+-]+$", var.repo_url))
    error_message = "Debe ser una URL https."
  }
}

variable "rama" {
  description = "Rama que se despliega"
  type        = string
  default     = "main"
}

variable "tipo_instancia" {
  description = "Tamano del servidor. Se limita a tipos pequenos para no disparar el costo"
  type        = string
  default     = "t3.micro"

  validation {
    condition     = contains(["t3.micro", "t3.small", "t2.micro"], var.tipo_instancia)
    error_message = "Use t3.micro, t3.small o t2.micro."
  }
}

variable "perfil_instancia" {
  description = "(Opcional) perfil de instancia para Session Manager. En AWS Academy: LabInstanceProfile"
  type        = string
  default     = ""
}
