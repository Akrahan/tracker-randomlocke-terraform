output "grafana" {
  description = "Dirección de Grafana en este ordenador"
  value       = "http://127.0.0.1:${docker_container.grafana.ports[0].external}"
}
