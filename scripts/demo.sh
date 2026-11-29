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

# Lo que hay que decir de lo que sale en la terminal (una idea por línea)
decir() { echo; echo "${N}${M}  🗣  Qué contar:${X}"; for l in "$@"; do case "$l" in "  "*) echo "${M}     ${l#  }${X}" ;; *) echo "${M}   • $l${X}" ;; esac; done; }

# Lo que hay que decir del código que se acaba de abrir (va justo debajo de cada trozo)
explica() { echo "${N}${Y}  📄 Qué contar de este código:${X}"; for l in "$@"; do case "$l" in "  "*) echo "${Y}     ${l#  }${X}" ;; *) echo "${Y}   ▸ $l${X}" ;; esac; done; }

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
  decir "Parto DE CERO: 0 contenedores, 0 redes, 0 volúmenes del proyecto. Nada creado a mano." \
        "Se han borrado también los DATOS: partidas (PostgreSQL) y dibujos (MinIO), y mis imágenes propias." \
        "  Las imágenes públicas (PostgreSQL, Nginx, Grafana…) se conservan: no hay que volver a descargarlas." \
        "Ahora Terraform lo crea TODO desde el código: primero dev y luego prod (unos 2 minutos)."
  pausa
  for e in dev prod; do
    INICIO=$(date +%s)
    echo; echo "${V}  ── $e: make init · make plan · make apply ──${X}"
    make --no-print-directory init ENV=$e >/dev/null && make --no-print-directory plan ENV=$e | grep -E 'Plan:' | sed 's/^/    /'
    make --no-print-directory apply ENV=$e | tail -4 | sed 's/^/    /'
    echo "    ${V}$e creado en $(( $(date +%s) - INICIO )) s${X}"
  done
  decir "init → prepara el entorno: el provider de Docker (traductor Terraform-Docker) y los módulos." \
        "plan → compara el código con lo que existe y propone: 33 recursos en dev, 36 en prod" \
        "  (prod: 1 web más + Redis, imagen y contenedor; el código es el mismo, cambia el tfvars)." \
        "apply → aplica EXACTAMENTE ese plan." \
        "Orden: no el del fichero; Terraform lo DEDUCE de las dependencias y hace en paralelo lo independiente:" \
        "  redes/volúmenes → PostgreSQL (espera a healthy) → preparar-db crea las tablas UNA vez → webs;" \
        "  a la vez MinIO → subir-sprites sube los 2050 dibujos; después Nginx y la monitorización." \
        "  Si un script de inicialización falla, una postcondition PARA el despliegue." \
        "Al acabar: web en 8100 (dev) y 8200 (prod), Grafana en 3100 y 3200. Los dos entornos a la vez."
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
decir "7 MÓDULOS = 7 piezas: red, base_datos, web, cache, balanceador, storage, monitorizacion." \
      "Un módulo es una pieza con HUECOS (variables): no sabe si es dev o prod." \
      "dev y prod usan LOS MISMOS módulos."
codigo terraform/envs/prod/main.tf 'module "web"' 1 14
explica "Esto es envs/prod/main.tf: MONTA el entorno llamando a los módulos (no crea contenedores él)." \
        "source → qué módulo uso (modules/web)." \
        "prefijo → todo se llama tracker-prod-… (dev y prod no chocan)." \
        "module.red.frontend, module.base_datos.host → la SALIDA de un módulo es la ENTRADA de otro." \
        "  De esas conexiones Terraform DEDUCE EL ORDEN (no del orden del fichero); lo independiente va en paralelo." \
        "db_usuario / db_password → vienen de secrets.auto.tfvars (fuera de Git), sensitive: nunca se ven." \
        "replicas → nº de webs (dentro del módulo: count). cache_host → si hay caché, dónde está Redis."
echo; echo "${V}  \$ diff dev/terraform.tfvars prod/terraform.tfvars${X}"
diff terraform/envs/dev/terraform.tfvars terraform/envs/prod/terraform.tfvars | grep '^[<>]' | sed 's/^</    dev  /; s/^>/    prod /'
decir "main.tf IGUAL en dev y prod: lo ÚNICO que cambia es terraform.tfvars." \
      "prod: 3 webs (dev 2) · caché sí · docs apagadas · puertos 8200/3200 (dev 8100/3100) · Telegram sí." \
      "Por eso el plan dio 33 recursos en dev y 36 en prod: 1 web más + Redis (imagen y contenedor)." \
      "Para tener 4 webs NO toco ningún módulo: cambio un número aquí." \
      "Frase: «mismo código, dos entornos distintos»."
pausa

# ---------------------------------------------------------------- 2. lo desplegado
parte "Lo desplegado: contenedores, redes y puertos"
ejecutar "docker ps --filter name=tracker-prod- --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'"
decir "12 contenedores en prod: Nginx, 3 webs, PostgreSQL, Redis, MinIO y 5 de monitorización." \
      "  (preparar-db y subir-sprites no salen: son de un solo uso y ya terminaron)." \
      "Nginx = la PUERTA: todo pasa por él y reparte. Webs = copias de la app: dan la interfaz, atienden la API" \
      "  y son las ÚNICAS que hablan con la base de datos y la caché." \
      "healthy = Docker comprueba que responde. Solo «Up» = en marcha sin comprobación" \
      "  (MinIO, Loki, Alloy: su imagen no trae herramientas para hacerla; Telegraf: no la definí)." \
      "PUERTOS: solo 2 con flecha → Nginx 127.0.0.1:8200->80 y Grafana 127.0.0.1:3200->3000 = las 2 únicas puertas." \
      "  127.0.0.1 = solo desde este ordenador. Sin flecha (8000/tcp, 5432/tcp) = escucha DENTRO de Docker, no publicado."
echo; echo "${V}  Redes de prod (internal = sin salida a internet):${X}"
for r in frontend backend almacenamiento monitorizacion grafana; do
  printf "    %-32s internal=%s  ·  %s\n" "tracker-prod-$r" "$(docker network inspect -f '{{.Internal}}' tracker-prod-$r)" \
    "$(docker network inspect -f '{{range .Containers}}{{.Name}} {{end}}' tracker-prod-$r | tr ' ' '\n' | sed 's/tracker-prod-//' | grep . | sort | paste -sd' ')"
done
decir "5 redes por función. Un contenedor SOLO VE a los que comparten red con él (sin publicar puertos)." \
      "frontend: Nginx y webs (reparto) · backend: webs, PostgreSQL y Redis (SOLO las webs llegan a los datos)" \
      "almacenamiento: Nginx y MinIO (dibujos) · monitorizacion: las 5 herramientas · grafana: solo Grafana." \
      "Nginx NO está en backend → no puede llegar a la base de datos." \
      "Internas (sin internet): backend, almacenamiento, monitorizacion. No internas: frontend y grafana" \
      "  (ahí Nginx y Grafana publican su puerto; Grafana además sale a Telegram)." \
      "Grafana con red propia: si toda la monitorización tuviera internet, también Telegraf y Alloy (acceso a Docker)."
codigo terraform/modules/red/main.tf 'resource "docker_network" "backend"' 0 3
explica "Así se declara una red: name = \${var.prefijo}-backend → tracker-prod-backend (en dev, tracker-dev-backend)." \
        "internal = true → SIN SALIDA a internet." \
        "internal decide si se puede SALIR; el puerto publicado decide si se puede ENTRAR. Son cosas distintas." \
        "Para hablar entre contenedores basta con estar en la misma red."
decir "dev es igual: tracker-dev-…, 2 webs, sin Redis, puertos 8100/3100. Cada entorno sus redes → no se ven."
pausa

# ---------------------------------------------------------------- 3. balanceador
parte "Nginx: única puerta y reparto round-robin"
codigo terraform/modules/balanceador/nginx.conf.tftpl 'upstream webs' 0 7
explica "Esto es la PLANTILLA de la configuración de Nginx (.tftpl): Terraform la rellena y la mete en el contenedor." \
        "upstream webs → el grupo de webs entre las que reparte." \
        "Sin directiva de política → ROUND-ROBIN: por turnos." \
        "%{ for w in webs } → bucle: una línea 'server' por web (2 en dev, 3 en prod; con 4 réplicas, 4 líneas)." \
        "server \${w}:8000 → nombre de la web y su puerto (por la red frontend)." \
        "resolve → vuelve a preguntar la IP por si la web se recrea · max_fails=2 fail_timeout=10s → la aparta 10 s si falla."
echo; echo "${V}  \$ 6 peticiones a $URL/status → cabecera X-Instancia:${X}"
for _ in $(seq 6); do echo "    $(peticion "$URL/status" | cut -d' ' -f2)"; done
decir "Nginx es el INTERMEDIARIO: el navegador entra por el 8200 de mi ordenador → Docker lo pasa al 80 de Nginx" \
      "  → Nginx elige una web, le pide la respuesta y la devuelve. El navegador nunca habla con las webs." \
      "6 peticiones: CADA WEB RESPONDE 2 → está repartiendo (el orden puede variar)." \
      "X-Instancia = la web que ha contestado. En la página: «Instancia: …» (lo pide el enunciado; recargar y cambia)." \
      "Por qué Nginx: reparte Y sirve los dibujos de MinIO, con una sola puerta." \
      "Por qué round-robin: peticiones cortas y parecidas, webs iguales y sin datos propios."
pausa

# ---------------------------------------------------------------- 4. alta disponibilidad (deja web-2 parada para la alerta)
parte "Alta disponibilidad: se cae una web y nadie lo nota"
codigo terraform/modules/balanceador/nginx.conf.tftpl 'proxy_next_upstream error' 2 3
explica "proxy_next_upstream → si la web que toca falla, Nginx LO INTENTA CON OTRA (como mucho 3 intentos)." \
        "Cuenta como fallo: no conecta, tarda demasiado, o responde 502/504." \
        "NO reintenta con 503: es el error de la app cuando cae la BD, común a todas (otra web no lo arreglaría)." \
        "proxy_connect_timeout 2s → espera 2 s a conectar, no los 60 s de serie."
codigo terraform/modules/web/main.tf 'restart = "unless-stopped"' 1 7
explica "restart = unless-stopped → si una web SE CAE SOLA, Docker la vuelve a arrancar." \
        "  (salvo si la paro yo a propósito, como ahora: por eso web-2 seguirá parada)." \
        "must_run = false → lo descubrí probando: con el valor por defecto, un terraform plan BORRABA un contenedor parado."
ejecutar "make --no-print-directory stop-web WEB=2 ENV=prod"
PARADA=$(date +%H:%M)
echo; echo "${V}  \$ 9 peticiones con web-2 parada:${X}"
for _ in $(seq 9); do echo "    $(peticion "$URL/status" | cut -d' ' -f1,2)"; done
decir "Paro la web 2: las 9 peticiones responden 200 (todo bien), solo de la web 1 y la 3." \
      "El usuario NO SE ENTERA de que falta una web." \
      "web-2 se queda parada A PROPÓSITO (desde las $PARADA): en 2-4 min llegará la alerta a Telegram (parte de alertas)." \
      "Límite: todo en una máquina; si cae la máquina, cae todo. Alta disponibilidad real = varias máquinas."
pausa

# ---------------------------------------------------------------- 5. caché
parte "Caché compartida (Redis, solo prod)"
codigo terraform/envs/prod/main.tf 'count  = var.cache_activada' 3 4
explica "count = var.cache_activada ? 1 : 0 → prod: 1 Redis · dev: 0 (no existe). Mismo código." \
        "red_backend → Redis está en backend: solo lo ven las webs." \
        "password → contraseña de secrets.auto.tfvars (sensitive). Redis no guarda nada en disco: es una caché."
RUN=$(curl -s -X POST "$URL/runs" -H 'Content-Type: application/json' -d '{"name":"ZZ demo"}' | sed -n 's/.*"id":\([0-9]*\).*/\1/p')
echo; echo "${V}  \$ dos lecturas del equipo de una partida de prueba:${X}"
for i in 1 2; do read -r _ INST CACHE < <(peticion "$URL/runs/$RUN/team"); echo "    lectura $i: X-Cache=$CACHE · $INST"; done
curl -s -o /dev/null -X DELETE "$URL/runs/$RUN"
decir "Redis guarda en memoria lo que se pide a menudo, para no ir siempre a PostgreSQL." \
      "MISS = no estaba: se lee de PostgreSQL y se guarda en Redis. HIT = ya estaba: se coge de Redis." \
      "Una web lo GUARDA y OTRA lo APROVECHA → todas usan el MISMO Redis." \
      "Dura 30 s (equipo) / 1 h (catálogos). Al modificar el equipo se borra de la caché, para que no quede viejo." \
      "Redis NO está caído en la demo (solo la web 2). Si cayera, la web seguiría desde PostgreSQL (lo enseño al final)."
pausa

# ---------------------------------------------------------------- 6. MinIO
parte "Dibujos (sprites) en MinIO, a través de Nginx y solo para leer"
codigo terraform/modules/balanceador/nginx.conf.tftpl 'location /sprites/' 0 6
explica "location /sprites/ → lo que empiece por /sprites/ va a MinIO; todo lo demás (/), a las webs." \
        "  Nginx elige la regla de prefijo MÁS LARGO (la más concreta)." \
        "limit_except GET { deny all; } → solo deja LEER; subir o borrar → 403." \
        "proxy_pass http://minio/sprites/ → /sprites/25.png = bucket «sprites», fichero «25.png»."
codigo scripts/sprites/subir_sprites.py 'POLITICA = {' 1 8
explica "Política del bucket (2.ª protección, en MinIO): solo s3:GetObject = leer un dibujo por su nombre." \
        "Sin listar, sin subir, sin borrar. Si una protección fallara, queda la otra."
echo; echo "${V}  \$ GET, PUT, DELETE y listar en /sprites/:${X}"
echo "    GET 25.png → $(curl -s -o /dev/null -w '%{http_code} %{content_type}' "$URL/sprites/25.png")"
echo "    PUT        → $(curl -s -o /dev/null -w '%{http_code}' -X PUT --data x "$URL/sprites/x.png")"
echo "    DELETE     → $(curl -s -o /dev/null -w '%{http_code}' -X DELETE "$URL/sprites/25.png")"
echo "    listar     → $(curl -s -o /dev/null -w '%{http_code}' "$URL/sprites/")"
decir "Sprites = DIBUJOS de los Pokémon (2050 PNG): los ficheros estáticos de la app." \
      "Están en MinIO, que SIMULA AMAZON S3: una sola copia para todas las webs (las webs no guardan nada)." \
      "Leer un dibujo → 200. Subir, borrar o listar → 403 PROHIBIDO." \
      "MinIO no publica puertos: solo se llega por Nginx, por la red almacenamiento." \
      "Los sube UNA VEZ el script de inicialización subir-sprites al desplegar (de PokeAPI, con reintentos)." \
      "Por qué esta imagen: la oficial de MinIO ya no se publica; uso la de Chainguard, fijada por su huella."
pausa

# ---------------------------------------------------------------- 7. monitorización y logs
parte "Monitorización: métricas (Telegraf → Prometheus) y logs (Alloy → Loki) en Grafana"
codigo terraform/modules/monitorizacion/telegraf.conf.tftpl '[[inputs.docker]]' 0 4
explica "Telegraf recoge CPU, MEMORIA y ESTADO de cada contenedor." \
        "endpoint = docker.sock → SE LO PREGUNTA A DOCKER por su API, como docker stats." \
        "container_name_include = tracker-prod-* → solo los de ESTE entorno."
codigo terraform/modules/monitorizacion/alloy.config.tftpl 'discovery.docker' 0 7
explica "Alloy recoge los LOGS de cada contenedor, también preguntando a Docker (como docker logs -f)." \
        "filter … tracker-prod- → solo los de este entorno."
EN_PROM=$(dentro tracker-prod-monitorizacion "http://tracker-prod-prometheus:9090/api/v1/query?query=count(docker_container_mem_usage)" | grep -o '"value":\[[^]]*\]' | grep -oE '"[0-9]+"' | tr -d '"')
echo; echo "    Prometheus tiene CPU y memoria de ${N}$EN_PROM${X} contenedores de prod (consultado desde dentro de la red monitorizacion)"
decir "2 cadenas: MÉTRICAS Telegraf → Prometheus (guarda 7 días) · LOGS Alloy → Loki (guarda 7 días)." \
      "GRAFANA lo enseña todo en una pantalla y avisa. Prometheus PIDE (pull, cada 15 s); Alloy EMPUJA (push)." \
      "Grafana (pestaña abierta) → panel «Contenedores» → elegir tracker-prod-web-2: su línea se CORTA y no escribe logs." \
      "Todo creado desde el código (provisioning). Grafana solo en 127.0.0.1 y con contraseña." \
      "POR QUÉ TELEGRAF Y NO cAdvisor: con Docker Desktop, las órdenes se dan desde Ubuntu y los contenedores" \
      "  viven en OTRA máquina; cAdvisor miraba en el sitio equivocado y no veía ninguno. Telegraf pregunta a Docker." \
      "  En un servidor Linux usaría cAdvisor." \
      "Por qué no ELK: pesa mucho más (1-2 GB solo Elasticsearch). Loki solo indexa el nombre del contenedor (~70 MiB)."
pausa

# ---------------------------------------------------------------- 8. alertas
parte "Alertas: Grafana → Telegram (solo prod)"
codigo terraform/modules/monitorizacion/grafana-alertas.yml.tftpl 'uid: web-caida' 0 16
explica "Regla «Web caída». Funciona como PASAR LISTA:" \
        "  \${webs_esperadas} → las webs que DEBERÍAN estar (web-1, 2 y 3, sale de replicas_web)." \
        "  unless … uptime_ns → QUITA las que Telegraf ve encendidas. Lo que queda = las caídas, CON SU NOMBRE." \
        "Grafana la revisa cada 30 s y espera 1 min para confirmarla (no avisa por un reinicio de segundos)."
codigo terraform/modules/monitorizacion/main.tf 'dynamic "upload"' 2 10
explica "dynamic + telegram_activado → el aviso a Telegram SOLO EXISTE EN PROD; en dev ni se crea." \
        "token y chat_id → SECRETOS (sensitive, en secrets.auto.tfvars). Nunca en el código ni en GitHub." \
        "Grafana SALE a internet por su red: no se abre ningún puerto."
decir "4 reglas: web caída, servicio caído (Nginx, BD, MinIO, Redis), CPU alta (80 % de un núcleo, 2 min)" \
      "  y errores 5xx (contados en los LOGS, con Loki)." \
      "dev no avisa al móvil: se rompe a menudo con las pruebas y acabaría ignorando los avisos." \
      "${N}MIRA EL MÓVIL${X}${M}: «🔴 Problemas (1) · tracker-prod-web-2 no está en marcha» (parada desde las $PARADA)." \
      "Si no ha llegado: pestaña de alertas de Grafana → «Web caída» en Firing (falta solo el envío)." \
      "${N}ESPERA A QUE LLEGUE antes de Enter${X}${M}: el Enter arranca la web 2."
pausa
ejecutar "make --no-print-directory start-web WEB=2 ENV=prod"
decir "Vuelvo a arrancar la web 2: en unos 5 minutos llegará «✅ Resuelto (1)»."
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
