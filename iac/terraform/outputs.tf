output "url" {
  description = "Pagina de la version 1 (responde 2 o 3 minutos despues, cuando termina de construirse la imagen)"
  value       = "http://${aws_instance.web.public_dns}"
}

output "instancia_id" {
  description = "Identificador del servidor"
  value       = aws_instance.web.id
}

output "ver_log_de_arranque" {
  description = "Comando para ver que hizo el servidor al arrancar"
  value       = "aws ec2 get-console-output --instance-id ${aws_instance.web.id} --latest --output text"
}

output "jenkins_url" {
  description = "Jenkins (solo si instalar_jenkins = true). Tarda unos 8 minutos en arrancar"
  value       = var.instalar_jenkins ? "http://${aws_instance.web.public_dns}:8080" : "Jenkins no instalado (instalar_jenkins = false)"
}

output "jenkins_clave_inicial" {
  description = "Comando para leer el usuario y la clave de Jenkins desde el log de consola (aparece unos minutos despues del arranque)"
  value       = var.instalar_jenkins ? "aws ec2 get-console-output --instance-id ${aws_instance.web.id} --latest --output text | grep JENKINS_CLAVE_INICIAL" : "Jenkins no instalado"
}
