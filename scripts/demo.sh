#!/usr/bin/env bash
# Presentación semiautomática del proyecto: cada parte dice lo esencial, enseña el código que importa
# (en la terminal y, si hay VS Code, abierto en esa línea), lo demuestra en vivo y espera a Enter.
#
#   make demo                    con los entornos ya levantados (lo normal en clase)
#   make demo DESDE_CERO=1       destruye dev y prod (¡borra sus datos!) y lo crea todo antes de empezar
#   make demo SIN_PAUSAS=1       sin esperar a Enter (para ensayar)
#   make demo SIN_EDITOR=1       sin abrir VS Code
#   make demo SIN_NAVEGADOR=1    sin abrir las pestañas (webs, Grafana, Telegram)
#
# No lee ni muestra ningún secreto ni el estado de Terraform.
set -uo pipefail

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
cd "$RAIZ" || exit 1
DESDE_CERO="${DESDE_CERO:-}"
SIN_PAUSAS="${SIN_PAUSAS:-}"
SIN_EDITOR="${SIN_EDITOR:-}"
SIN_NAVEGADOR="${SIN_NAVEGADOR:-}"

# ---------------------------------------------------------------- utilidades de presentación
N=$'\e[1m'; T=$'\e[2m'; A=$'\e[36m'; V=$'\e[32m'; R=$'\e[31m'; M=$'\e[35m'; Y=$'\e[33m'; X=$'\e[0m'
PARTE=0

# Si la terminal se cierra, read falla: la demo se acaba (no sigue sola sin nadie delante)
pausa() { [ -n "$SIN_PAUSAS" ] && return; echo; read -r -p "${T}  ⏎ Enter para seguir${X}" _ || salir; }

parte() {
  PARTE=$((PARTE + 1)); echo; echo
  echo "${N}${A}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${X}"
  echo "${N}${A}  $PARTE. $*${X}"
  echo "${N}${A}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${X}"
}

# Lo esencial que hay que decir (una idea por línea)
decir() { echo; echo "${N}${M}  Qué contar:${X}"; for l in "$@"; do echo "${M}   • $l${X}"; done; }

# Enseña el trozo de un fichero alrededor de la primera línea que contiene PATRON y lo abre en VS Code
# Uso: codigo FICHERO PATRON [líneas antes] [líneas después]
codigo() {
  local f="$1" p="$2" antes="${3:-2}" despues="${4:-6}" l i fin
  l=$(grep -n -m1 -F -- "$p" "$f" | cut -d: -f1)
  [ -z "$l" ] && { echo "${R}  (no se encuentra «$p» en $f)${X}"; return; }
  i=$(( l > antes ? l - antes : 1 )); fin=$(( l + despues ))
  echo; echo "${Y}  ┌─ $f:$l${X}"
  sed -n "${i},${fin}p" "$f" | awk -v i="$i" -v l="$l" -v y="$Y" -v n="$N" -v x="$X" \
    '{ num = i + NR - 1; if (num == l) printf "%s  │%s%4d %s%s\n", y, n, num, $0, x; else printf "%s  │%s%4d %s\n", y, x, num, $0 }'
  echo "${Y}  └─${X}"
  if [ -z "$SIN_EDITOR" ] && command -v code >/dev/null; then code --reuse-window -g "$RAIZ/$f:$l" >/dev/null 2>&1 & fi
}

# Ejecuta un comando enseñándolo antes
ejecutar() { echo; echo "${V}  \$ $*${X}"; eval "$@" 2>&1 | sed 's/^/    /'; }

# Mira desde dentro de una red de Docker (contenedores de un solo uso)
resuelve() { docker run --rm --network "$1" --entrypoint getent nginx:1.28-alpine hosts "$2" >/dev/null 2>&1; }
dentro() { docker run --rm --network "$1" --entrypoint wget grafana/grafana:13.3.2 -qO- "$2"; }
# UNA sola petición y, de su respuesta: código, X-Instancia y X-Cache
# (pedir cada dato por separado serían varias peticiones, y cada una caería en otra réplica)
peticion() {
  curl -s -D - -o /dev/null "$1" | tr -d '\r' |
    awk 'NR==1 {c=$2} tolower($1)=="x-instancia:" {i=$2} tolower($1)=="x-cache:" {k=$2} END {print c, i, k}'
}

tf() { terraform -chdir="terraform/envs/$1" "${@:2}"; }

# Abre una dirección en el navegador por defecto (explorer.exe desde WSL; xdg-open en Linux)
abrir() {
  if command -v explorer.exe >/dev/null; then explorer.exe "$1" >/dev/null 2>&1 || true
  elif command -v xdg-open >/dev/null; then xdg-open "$1" >/dev/null 2>&1 &
  fi
}

# ---------------------------------------------------------------- salir de verdad
# Ctrl+C (o cerrar la terminal) termina la demo y todo lo que haya lanzado. Ctrl+Z la dejaría
# suspendida en segundo plano (parece cerrada pero sigue viva), así que se ignora y se avisa.
salir() {
  trap - INT TERM HUP
  echo; echo "${R}  Demo interrumpida.${X}"
  pkill -P $$ 2>/dev/null   # lo que haya lanzado la demo (curl, terraform, docker run…)
  exit 130
}
trap salir INT TERM HUP
trap 'echo; echo "${Y}  Ctrl+Z no está permitido aquí: para salir, Ctrl+C.${X}"' TSTP

# ---------------------------------------------------------------- una sola demo a la vez
# Dos demos a la vez pararían webs, crearían y destruirían los mismos entornos al mismo tiempo
# (se descartan esta misma demo y sus subprocesos, que tienen la misma línea de órdenes)
OTRAS=$(ps -eo pid=,ppid=,args= | awk -v yo=$$ '$3 == "bash" && $4 == "scripts/demo.sh" && $1 != yo && $2 != yo {print $1}')
if [ -n "$OTRAS" ]; then
  echo "${R}Hay otra demo en marcha (procesos: $(echo $OTRAS | tr '\n' ' ')). Ciérrala con Ctrl+C en su terminal y vuelve a lanzar esta.${X}"
  exit 1
fi

# ---------------------------------------------------------------- portada

cat <<EOF
${N}${A}
   Tracker Randomlocke · Infraestructura como código con Terraform
   Práctica 2 · Redes Avanzadas
${X}
   Nginx (balanceador) · 2-3 webs FastAPI · PostgreSQL · Redis · MinIO (S3)
   Telegraf + Prometheus · Alloy + Loki · Grafana · alertas a Telegram
   Dos entornos a la vez (dev y prod), todo creado por Terraform y lanzado con make

${T}   Enter avanza · Ctrl+C sale en cualquier momento${X}
EOF
if [ -n "$DESDE_CERO" ]; then echo "   ${N}Modo:${X} desde cero (destruye y recrea dev y prod)"
else echo "   ${N}Modo:${X} con los entornos ya levantados  ${T}(para empezar de cero: make demo DESDE_CERO=1)${X}"; fi
pausa

# ---------------------------------------------------------------- 0. desde cero (opcional)
if [ -n "$DESDE_CERO" ]; then
  parte "Desde cero: borrar todo y volver a crearlo"
  echo "${R}  Esto destruye dev y prod, con sus bases de datos y sus dibujos.${X}"
  read -r -p "  Escribe BORRAR para seguir: " ok
  [ "$ok" = BORRAR ] || { echo "  Cancelado."; exit 1; }
  for e in dev prod; do tf "$e" destroy -auto-approve -input=false >/dev/null && echo "  $e destruido"; done
  # Restos de un despliegue a medias (un contenedor de un solo uso que falló queda fuera del estado
  # y bloquearía el borrado de su imagen): se quitan antes de borrar las imágenes propias
  docker rm -f tracker-dev-preparar-db tracker-prod-preparar-db tracker-dev-subir-sprites tracker-prod-subir-sprites >/dev/null 2>&1
  docker image rm tracker-dev-web:latest tracker-prod-web:latest tracker-dev-sprites:latest tracker-prod-sprites:latest >/dev/null 2>&1
  echo; echo "${V}  Lo que queda del proyecto en Docker (todo lo que empieza por tracker-):${X}"
  echo "    Contenedores: $(docker ps -aq --filter name=tracker- | wc -l)"
  echo "    Redes:        $(docker network ls -q --filter name=tracker- | wc -l)"
  echo "    Volúmenes:    $(docker volume ls -q --filter name=tracker- | wc -l)"
  decir "Cero contenedores, redes y volúmenes: no hay nada creado a mano." \
        "Ahora Terraform lo crea todo: primero dev y luego prod (varios minutos)."
  pausa
  for e in dev prod; do
    INICIO=$(date +%s)
    echo; echo "${V}  ── $e: make init · make plan · make apply ──${X}"
    make --no-print-directory init ENV=$e >/dev/null && make --no-print-directory plan ENV=$e | grep -E 'Plan:' | sed 's/^/    /'
    make --no-print-directory apply ENV=$e | tail -4 | sed 's/^/    /'
    echo "    ${V}$e creado en $(( $(date +%s) - INICIO )) s${X}"
  done
  pausa
fi

for e in dev prod; do
  [ -n "$(docker ps -q --filter name=^tracker-$e-balanceador$)" ] || { echo "${R}Falta el entorno $e: make apply ENV=$e (o make demo DESDE_CERO=1)${X}"; exit 1; }
done
URL_DEV=$(tf dev output -raw url); URL=$(tf prod output -raw url)
GRAFANA_DEV=$(tf dev output -raw grafana); GRAFANA=$(tf prod output -raw grafana)

# Con los entornos listos, se abre todo lo que se enseña en la presentación (una pestaña cada uno)
if [ -z "$SIN_NAVEGADOR" ] && [ -z "$SIN_PAUSAS" ]; then
  echo; echo "${V}  Abriendo en el navegador:${X}"
  for u in "$URL_DEV" "$URL" "$GRAFANA_DEV/d/contenedores" "$GRAFANA/d/contenedores" "$GRAFANA/alerting/list" "https://web.telegram.org/"; do
    echo "    $u"; abrir "$u"; sleep 1
  done
  echo "    ${T}(webs de dev y prod, panel de Grafana de los dos entornos, alertas de prod y Telegram)${X}"
  pausa
fi

# ---------------------------------------------------------------- 1. el código
parte "El código: módulos reutilizables y un tfvars por entorno"
ejecutar "find terraform/modules -maxdepth 1 -mindepth 1 -type d | sort | sed 's#terraform/modules/##' | paste -sd' '"
codigo terraform/envs/prod/main.tf 'module "web"' 1 14
echo; echo "${V}  \$ diff dev/terraform.tfvars prod/terraform.tfvars${X}"
diff terraform/envs/dev/terraform.tfvars terraform/envs/prod/terraform.tfvars | grep '^[<>]' | sed 's/^</    dev  /; s/^>/    prod /'
decir "7 módulos (red, base_datos, web, cache, balanceador, storage, monitorizacion): dev y prod llaman a los MISMOS." \
      "envs/dev/main.tf y envs/prod/main.tf son idénticos; lo único que cambia es terraform.tfvars." \
      "Las salidas de un módulo son entradas de otro (module.web.nombres → balanceador): Terraform deduce el orden." \
      "Contraseñas en secrets.auto.tfvars (fuera de Git), variables sensitive: el plan enseña (sensitive value)."
pausa

# ---------------------------------------------------------------- 2. lo desplegado
parte "Lo desplegado: contenedores, redes y puertos"
ejecutar "docker ps --filter name=tracker-prod- --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'"
echo; echo "${V}  Redes de prod (internal = sin salida a internet):${X}"
for r in frontend backend almacenamiento monitorizacion grafana; do
  printf "    %-32s internal=%s  ·  %s\n" "tracker-prod-$r" "$(docker network inspect -f '{{.Internal}}' tracker-prod-$r)" \
    "$(docker network inspect -f '{{range .Containers}}{{.Name}} {{end}}' tracker-prod-$r | tr ' ' '\n' | sed 's/tracker-prod-//' | grep . | sort | paste -sd' ')"
done
codigo terraform/modules/red/main.tf 'resource "docker_network" "backend"' 0 3
decir "Solo 2 contenedores publican puerto, y en 127.0.0.1: Nginx (8200) y Grafana (3200). El resto, ninguno." \
      "5 redes por función: frontend (Nginx↔webs), backend (webs↔PostgreSQL/Redis), almacenamiento (Nginx↔MinIO)," \
      "  monitorizacion (Telegraf, Prometheus, Alloy, Loki, Grafana) y grafana (solo Grafana, salida a Telegram)." \
      "Un contenedor solo ve a los de su red. internal = true: sin salida a internet (backend, almacenamiento, monitorizacion)." \
      "dev es igual con otros nombres (tracker-dev-…) y puertos (8100, 3100): los dos a la vez."
pausa

# ---------------------------------------------------------------- 3. balanceador
parte "Nginx: única puerta y reparto round-robin"
codigo terraform/modules/balanceador/nginx.conf.tftpl 'upstream webs' 0 7
echo; echo "${V}  \$ 6 peticiones a $URL/status → cabecera X-Instancia:${X}"
for _ in $(seq 6); do echo "    $(peticion "$URL/status" | cut -d' ' -f2)"; done
decir "Nginx es un proxy inverso: el navegador solo habla con él (puerto 80 dentro, 127.0.0.1:8200 fuera)." \
      "upstream webs = las réplicas. Sin directiva de política → round-robin: por turnos 1, 2, 3, 1…" \
      "Terraform genera este fichero (templatefile): un bucle escribe un 'server' por réplica de replicas_web." \
      "Por qué round-robin: peticiones cortas y réplicas iguales; la app no guarda nada en cada web (sin estado)." \
      "La web enseña en qué instancia has caído: cabecera X-Instancia y la etiqueta «Instancia: …» de la página."
pausa

# ---------------------------------------------------------------- 4. alta disponibilidad (deja web-2 parada para la alerta)
parte "Alta disponibilidad: se cae una web y nadie lo nota"
codigo terraform/modules/balanceador/nginx.conf.tftpl 'proxy_next_upstream error' 2 3
codigo terraform/modules/web/main.tf 'restart = "unless-stopped"' 1 7
ejecutar "make --no-print-directory stop-web WEB=2 ENV=prod"
PARADA=$(date +%H:%M)
echo; echo "${V}  \$ 9 peticiones con web-2 parada:${X}"
for _ in $(seq 9); do echo "    $(peticion "$URL/status" | cut -d' ' -f1,2)"; done
decir "web-2 está parada y todas las respuestas son 200: Nginx reintenta en otra web (proxy_next_upstream)." \
      "max_fails=2 fail_timeout=10s: tras 2 fallos la aparta 10 s; proxy_connect_timeout 2s: no espera 60 s." \
      "restart = unless-stopped: si una web se cae sola, Docker la levanta. must_run = false: un plan no borra la parada." \
      "web-2 se queda parada A PROPÓSITO (desde las $PARADA): en 2-4 min llegará la alerta a Telegram."
pausa

# ---------------------------------------------------------------- 5. caché
parte "Caché compartida (Redis, solo prod)"
codigo terraform/envs/prod/main.tf 'count  = var.cache_activada' 3 4
RUN=$(curl -s -X POST "$URL/runs" -H 'Content-Type: application/json' -d '{"name":"ZZ demo"}' | sed -n 's/.*"id":\([0-9]*\).*/\1/p')
echo; echo "${V}  \$ dos lecturas del equipo de una partida de prueba:${X}"
for i in 1 2; do read -r _ INST CACHE < <(peticion "$URL/runs/$RUN/team"); echo "    lectura $i: X-Cache=$CACHE · $INST"; done
curl -s -o /dev/null -X DELETE "$URL/runs/$RUN"
decir "count = var.cache_activada ? 1 : 0 → Redis existe en prod y no en dev, con el mismo código." \
      "MISS en una web y HIT en otra: todas las réplicas usan el MISMO Redis (red backend)." \
      "Si Redis cae, la web sigue desde PostgreSQL (X-Cache: DEGRADED). Redis con contraseña y sin disco."
pausa

# ---------------------------------------------------------------- 6. MinIO
parte "Dibujos (sprites) en MinIO, a través de Nginx y solo para leer"
codigo terraform/modules/balanceador/nginx.conf.tftpl 'location /sprites/' 0 6
codigo scripts/sprites/subir_sprites.py 'POLITICA = {' 1 8
echo; echo "${V}  \$ GET, PUT, DELETE y listar en /sprites/:${X}"
echo "    GET 25.png → $(curl -s -o /dev/null -w '%{http_code} %{content_type}' "$URL/sprites/25.png")"
echo "    PUT        → $(curl -s -o /dev/null -w '%{http_code}' -X PUT --data x "$URL/sprites/x.png")"
echo "    DELETE     → $(curl -s -o /dev/null -w '%{http_code}' -X DELETE "$URL/sprites/25.png")"
echo "    listar     → $(curl -s -o /dev/null -w '%{http_code}' "$URL/sprites/")"
decir "Nginx elige la regla de prefijo más largo: /sprites/… va a MinIO, todo lo demás (/) a las webs." \
      "MinIO simula Amazon S3: bucket «sprites» con 2050 PNG; una sola copia para todas las réplicas." \
      "Solo lectura en dos capas: Nginx (limit_except GET → 403) y la política del bucket (solo s3:GetObject)." \
      "MinIO no publica puertos y está en la red almacenamiento: Nginx llega a él sin entrar en backend." \
      "Los dibujos los sube una vez el contenedor de un solo uso subir-sprites (script de inicialización)."
pausa

# ---------------------------------------------------------------- 7. aislamiento
parte "Aislamiento: cada uno solo ve lo que necesita"
codigo terraform/modules/balanceador/main.tf 'networks_advanced' 0 7
echo; echo "${V}  Desde la red frontend (donde está Nginx):${X}"
for h in balanceador db minio loki; do resuelve tracker-prod-frontend tracker-prod-$h && echo "    tracker-prod-$h → ${V}se ve${X}" || echo "    tracker-prod-$h → ${R}no existe para esta red${X}"; done
echo "${V}  Desde la monitorización de dev hacia prod:${X}"
resuelve tracker-dev-monitorizacion tracker-prod-loki && echo "    tracker-prod-loki → se ve" || echo "    tracker-prod-loki → ${R}no existe para dev${X}"
decir "Nginx está en frontend y almacenamiento, NUNCA en backend: no puede llegar a la base de datos." \
      "Si alguien se apoderase de una web, vería la BD (la necesita), pero no MinIO, ni Grafana, ni el socket de Docker." \
      "dev y prod tienen redes distintas: no se ven entre sí." \
      "Defensa en profundidad: puerto en 127.0.0.1 + red interna + usuario sin root + contraseña."
pausa

# ---------------------------------------------------------------- 8. monitorización y logs
parte "Monitorización: métricas (Telegraf → Prometheus) y logs (Alloy → Loki) en Grafana"
codigo terraform/modules/monitorizacion/telegraf.conf.tftpl '[[inputs.docker]]' 0 4
codigo terraform/modules/monitorizacion/alloy.config.tftpl 'discovery.docker' 0 7
EN_PROM=$(dentro tracker-prod-monitorizacion "http://tracker-prod-prometheus:9090/api/v1/query?query=count(docker_container_mem_usage)" | grep -o '"value":\[[^]]*\]' | grep -oE '"[0-9]+"' | tr -d '"')
echo; echo "    Prometheus tiene CPU y memoria de ${N}$EN_PROM${X} contenedores de prod (consultado desde dentro de la red monitorizacion)"
decir "Telegraf y Alloy preguntan al motor de Docker por su API (el socket), como docker stats y docker logs -f." \
      "Prometheus va a PEDIR las métricas a Telegraf cada 15 s (pull); Alloy EMPUJA los logs a Loki (push)." \
      "Por qué Telegraf y no cAdvisor: con Docker Desktop + WSL, cAdvisor recibe las carpetas de Ubuntu, no las de la" \
      "  máquina donde viven los contenedores, y no ve ninguno. Telegraf pregunta a la API, que sí llega. En Linux: cAdvisor." \
      "Loki solo indexa la etiqueta container_name (~70 MiB frente a 1-2 GB de Elasticsearch)." \
      "Grafana (pestaña ya abierta): panel «Contenedores» → elige web-2 en el desplegable (CPU a cero, sin logs)." \
      "Todo creado desde el código (provisioning): fuentes, panel y alertas. Solo en 127.0.0.1, con contraseña."
pausa

# ---------------------------------------------------------------- 9. alertas
parte "Alertas: Grafana → Telegram (solo prod)"
codigo terraform/modules/monitorizacion/grafana-alertas.yml.tftpl 'uid: web-caida' 0 16
codigo terraform/modules/monitorizacion/main.tf 'dynamic "upload"' 2 10
decir "4 reglas: web caída, servicio caído, CPU alta (80 % de un núcleo, 2 min) y errores 5xx (contados en los logs, Loki)." \
      "Web caída pasa lista: webs esperadas (desde replicas_web) menos las que Telegraf ve → dice CUÁL falta." \
      "Telegram solo en prod: telegram_activado en el tfvars; con dynamic, en dev el bloque ni existe." \
      "Token y chat: variables sensitive en secrets.auto.tfvars. Grafana sale a internet por su red; no se abre ningún puerto." \
      "${N}MIRA EL MÓVIL${X}${M}: «🔴 Problemas (1) · tracker-prod-web-2 no está en marcha» (web-2 parada desde las $PARADA)."
pausa
ejecutar "make --no-print-directory start-web WEB=2 ENV=prod"
echo "    ${T}En unos 5 minutos llegará «✅ Resuelto (1)».${X}"
pausa

# ---------------------------------------------------------------- 10. cambio en directo
parte "Cambio en directo: ¿qué pasa con replicas_web = 4 en prod? (solo plan, no se aplica)"
decir "Predicción: se crea web-4; se reemplaza Nginx (una línea 'server' más) y Grafana (Web caída espera 4)."
echo; echo "${V}  \$ terraform plan -var replicas_web=4   (sin guardar ni aplicar)${X}"
tf prod plan -var replicas_web=4 -lock=false -input=false -no-color 2>&1 | grep -E '^  # |^Plan:' | sed 's/^/    /'
decir "El plan compara código, estado y realidad, y propone el mínimo de cambios." \
      "Nginx y Grafana se reemplazan porque su configuración va dentro del contenedor (upload): no se cambia en caliente." \
      "make plan guarda el plan y make apply aplica exactamente ese: se aplica lo que se ha revisado."
pausa

# ---------------------------------------------------------------- 11. pruebas
parte "Pruebas automáticas"
ejecutar "make --no-print-directory test ENV=prod | tail -1"
ejecutar "make --no-print-directory test ENV=dev | tail -1"
echo; echo "    ${T}make test-infra ENV=prod comprueba los 10 límites de la infraestructura (23/23); salida en docs/pruebas/.${X}"
decir "make test: 51 pruebas de la API pasando por Nginx, como un usuario, en los dos entornos." \
      "make test-infra: puertos, reparto, alta disponibilidad, caché, MinIO, redes, Grafana, datos, alertas y secretos."
pausa

# ---------------------------------------------------------------- cierre
parte "Resumen"
cat <<EOF

   ${N}Una sola puerta${X}       Nginx en 127.0.0.1, round-robin entre 2 (dev) / 3 (prod) webs
   ${N}Alta disponibilidad${X}   reintento en otra web, apartar la caída, reinicio automático
   ${N}Datos${X}                 PostgreSQL + Redis (prod) en red interna; dibujos en MinIO (S3) de solo lectura
   ${N}Monitorización${X}        Telegraf/Prometheus + Alloy/Loki + Grafana, alertas a Telegram en prod
   ${N}Seguridad${X}             5 redes por función, secretos sensitive fuera de Git, sin root, imágenes fijadas
   ${N}Infraestructura${X}       7 módulos, un tfvars por entorno, make para todo, plan antes de cada cambio

   ${T}Gracias. Código: terraform/ · Documentación: README.md y docs/${X}
EOF
echo
