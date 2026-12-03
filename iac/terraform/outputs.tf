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
