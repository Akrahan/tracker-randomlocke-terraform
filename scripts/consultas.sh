#!/usr/bin/env bash
# Consultas de ejemplo para Grafana → Explore, listas para copiar y pegar, con el entorno ya puesto.
#   make consultas ENV=prod              las enseña
#   make consultas ENV=prod COMPROBAR=1  además las lanza contra Prometheus y Loki y dice si responden
# Cómo usarlas: Grafana → Explore → arriba a la izquierda, elegir la fuente (Prometheus o Loki)
# → pasar el editor de «Builder» a «Code» → pegar → Run query (o Shift+Enter).
set -uo pipefail

ENV="${1:?Uso: consultas.sh dev|prod}"
P="tracker-$ENV"
COMPROBAR="${COMPROBAR:-}"
N=$'\e[1m'; T=$'\e[2m'; A=$'\e[36m'; V=$'\e[32m'; R=$'\e[31m'; Y=$'\e[33m'; X=$'\e[0m'

# fuente | qué responde | consulta
CONSULTAS=$(cat <<EOF
#Prometheus · métricas (Telegraf → Prometheus)
prometheus|Cuántos contenedores del entorno están en marcha|count(docker_container_status_uptime_ns{container_name=~"$P-.+"})
prometheus|Qué contenedores están en marcha (uno por fila)|docker_container_status_uptime_ns{container_name=~"$P-.+"}
prometheus|Horas que lleva encendido cada contenedor|docker_container_status_uptime_ns{container_name=~"$P-.+"} / 1e9 / 3600
prometheus|CPU de cada contenedor (% de un núcleo; con 8 núcleos, máximo 800 %)|docker_container_cpu_usage_percent{container_name=~"$P-.+", cpu="cpu-total"}
prometheus|CPU solo de las webs|docker_container_cpu_usage_percent{container_name=~"$P-web-.+", cpu="cpu-total"}
prometheus|Memoria de cada contenedor, en MiB|docker_container_mem_usage{container_name=~"$P-.+"} / 1024 / 1024
prometheus|Los 3 contenedores que más memoria usan (MiB)|topk(3, docker_container_mem_usage{container_name=~"$P-.+"}) / 1024 / 1024
prometheus|Memoria total del entorno (MiB)|sum(docker_container_mem_usage{container_name=~"$P-.+"}) / 1024 / 1024
prometheus|Memoria de una web concreta (MiB)|docker_container_mem_usage{container_name="$P-web-1"} / 1024 / 1024
prometheus|Cuántas veces ha reiniciado Docker cada contenedor|docker_container_status_restart_count{container_name=~"$P-.+"}
prometheus|Si Prometheus consigue pedir los datos a Telegraf (1 = sí)|up{job="telegraf"}
#Loki · logs (Alloy → Loki)
loki|Logs de Nginx (todas las peticiones)|{container_name="$P-balanceador"}
loki|Peticiones a rutas que no existen (404)|{container_name="$P-balanceador"} |= " 404 "
loki|Errores del servidor (5xx), como cuenta la alerta|{container_name="$P-balanceador"} |~ \`HTTP/[0-9.]+" 5[0-9]{2} \`
loki|Peticiones de dibujos a MinIO|{container_name="$P-balanceador"} |= "/sprites/"
loki|Logs de todas las webs a la vez|{container_name=~"$P-web-.+"}
loki|Logs de una web concreta|{container_name="$P-web-2"}
loki|Errores en las webs (sin distinguir mayúsculas)|{container_name=~"$P-web-.+"} |~ "(?i)error|exception"
loki|Logs de la base de datos|{container_name="$P-db"}
loki|Líneas de log por minuto de cada contenedor (gráfico)|sum by (container_name) (count_over_time({container_name=~"$P-.+"} [1m]))
loki|Peticiones atendidas por cada web en 5 min (el reparto)|sum by (container_name) (count_over_time({container_name=~"$P-web-.+"} |= "HTTP/1.1" [5m]))
EOF
)

# Lanza una consulta desde dentro de la red de monitorización (ni Prometheus ni Loki publican puertos)
comprobar() {
  local fuente="$1" q="$2" url
  if [ "$fuente" = prometheus ]; then url="http://$P-prometheus:9090/api/v1/query"
  else url="http://$P-loki:3100/loki/api/v1/query_range"; fi
  docker run --rm --network "$P-monitorizacion" --entrypoint sh grafana/grafana:13.3.2 -c \
    'wget -qO- "$0?query=$(printf %s "$1" | od -An -tx1 | tr -d " \n" | sed "s/../%&/g")&limit=5"' "$url" "$q" 2>/dev/null |
    grep -q '"status":"success"'
}

echo
echo "${N}Consultas para Grafana → Explore · entorno $ENV${X}"
echo "${T}Cómo: Explore → elegir la fuente (Prometheus o Loki) → editor en «Code» → pegar → Run query (Shift+Enter).${X}"
echo "${T}Grafana de $ENV: http://127.0.0.1:$([ "$ENV" = dev ] && echo 3100 || echo 3200)/explore${X}"
BIEN=0; MAL=0
while IFS= read -r linea; do
  case "$linea" in
    "#"*) echo; echo "${N}${A}━━ ${linea#\#} ━━${X}"; continue ;;
  esac
  # fuente y título no llevan «|»; la consulta sí puede (|=, |~), así que es todo lo que queda
  fuente="${linea%%|*}"; resto="${linea#*|}"; titulo="${resto%%|*}"; consulta="${resto#*|}"
  echo; echo "  ${Y}▸ $titulo${X}"
  echo "    $consulta"
  if [ -n "$COMPROBAR" ]; then
    if comprobar "$fuente" "$consulta"; then echo "    ${V}✅ responde${X}"; BIEN=$((BIEN + 1))
    else echo "    ${R}❌ no responde${X}"; MAL=$((MAL + 1)); fi
  fi
done <<<"$CONSULTAS"
echo
[ -n "$COMPROBAR" ] && { echo "Comprobadas: $BIEN responden, $MAL fallan"; [ "$MAL" -eq 0 ]; }
