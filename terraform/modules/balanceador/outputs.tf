output "url" {
  description = "Dirección de la aplicación (entrada por Nginx)"
  value       = "http://127.0.0.1:${docker_container.balanceador.ports[0].external}"
}
