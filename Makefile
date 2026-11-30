# Automatiza Terraform, las pruebas y la demo de cada entorno.
# Uso: make <comando> ENV=dev|prod   (si no se indica, ENV=dev). «make» a secas muestra la ayuda.

.DEFAULT_GOAL := help

ENV ?= dev
TF  := terraform -chdir=terraform/envs/$(ENV)
PLAN := terraform/envs/$(ENV)/plan.tfplan
SERVICIO ?= balanceador
WEB ?= 1
# Grupo dueño del socket de Docker (cambia en cada ordenador): Telegraf y Alloy lo necesitan para leer la API sin ser root
export TF_VAR_gid_docker := $(shell stat -c '%g' /var/run/docker.sock 2>/dev/null)

.PHONY: help comprobar-env init plan apply destroy fmt validate output web grafana ps logs consultas test test-infra stop-web start-web stop-cache start-cache demo

# La ayuda se genera sola a partir de los comentarios: «##@ Grupo» abre un grupo y
# «objetivo: ... ## descripción | ejemplo» describe cada comando.
help: ## Muestra esta ayuda | make help
	@echo ""
	@echo "Uso: make <comando> ENV=dev|prod     (si no se indica, ENV=dev)"
	@echo "Primera vez: copia terraform/envs/<entorno>/secrets.auto.tfvars.example como secrets.auto.tfvars y rellénalo."
	@echo "Flujo normal: make init → make plan → make apply   (y make destroy para borrarlo)"
	@awk 'BEGIN {FS = ":.*## "} \
		/^##@ / {printf "\n\033[1m%s\033[0m\n", substr($$0, 5); next} \
		/^[a-zA-Z0-9_-]+:.*## / {split($$2, p, " \\| "); printf "  \033[36m%-12s\033[0m %s\n", $$1, p[1]; if (p[2] != "") printf "  %-12s \033[2m→ %s\033[0m\n", "", p[2]}' $(MAKEFILE_LIST)
	@echo ""

comprobar-env:
	@case "$(ENV)" in dev|prod) ;; *) echo "ENV debe ser dev o prod (has puesto '$(ENV)')"; exit 1 ;; esac

##@ Desplegar (Terraform)

init: comprobar-env ## Prepara el entorno: descarga el provider y registra los módulos (una vez por entorno) | make init ENV=prod
	$(TF) init

plan: comprobar-env ## Enseña qué se va a crear, cambiar o destruir, y lo guarda | make plan ENV=prod
	$(TF) plan -out=plan.tfplan

apply: comprobar-env ## Aplica exactamente el último plan guardado (sin plan, se niega) | make apply ENV=prod
	@test -f $(PLAN) || { echo "No hay plan guardado: primero, make plan ENV=$(ENV)"; exit 1; }
	$(TF) apply plan.tfplan
	@rm -f $(PLAN)

destroy: comprobar-env ## Borra el entorno entero: contenedores, redes y volúmenes con sus datos (pide confirmación) | make destroy ENV=dev
	$(TF) destroy

fmt: ## Da formato a todos los ficheros de Terraform | make fmt
	terraform fmt -recursive terraform

validate: comprobar-env ## Comprueba que el código de Terraform es válido | make validate ENV=prod
	$(TF) validate

output: comprobar-env ## Muestra las direcciones del entorno (web y Grafana) | make output ENV=prod
	$(TF) output

##@ Usar y mirar

# Abre "$$url" en el navegador: explorer.exe abre el de Windows desde WSL (devuelve error
# aunque funcione, de ahí el || true); en Linux, xdg-open. Solo direcciones, nunca credenciales.
ABRIR = if command -v explorer.exe >/dev/null; then explorer.exe "$$url" || true; \
	elif command -v xdg-open >/dev/null; then xdg-open "$$url"; \
	else echo "Ábrelo en el navegador"; fi

web: comprobar-env ## Abre la web del entorno en el navegador (entra por Nginx) | make web ENV=prod
	@url="$$($(TF) output -raw url)"; echo "Web de $(ENV): $$url"; $(ABRIR)

grafana: comprobar-env ## Abre el panel de Grafana del entorno (pide usuario y contraseña) | make grafana ENV=prod
	@url="$$($(TF) output -raw grafana)/d/contenedores"; echo "Grafana de $(ENV): $$url"; $(ABRIR)

ps: comprobar-env ## Estado y puertos de los contenedores del entorno | make ps ENV=prod
	docker ps -a --filter name=tracker-$(ENV)- --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"

logs: comprobar-env ## Últimas 30 líneas del log de un contenedor (por defecto, el balanceador) | make logs ENV=prod SERVICIO=web-2
	docker logs --tail 30 tracker-$(ENV)-$(SERVICIO)

consultas: comprobar-env ## Consultas de ejemplo (Prometheus y Loki) para copiar en Grafana → Explore | make consultas ENV=prod   ·   COMPROBAR=1 (las lanza y dice si responden)
	@COMPROBAR="$(COMPROBAR)" bash scripts/consultas.sh $(ENV)

##@ Probar

test: comprobar-env ## Pasa las 51 pruebas de la API entrando por Nginx | make test ENV=prod
	docker run --rm --network tracker-$(ENV)-frontend \
		-e BASE_URL=http://tracker-$(ENV)-balanceador \
		-v "$(CURDIR)/tests:/tests:ro" python:3.12-slim \
		sh -c "pip install --quiet --root-user-action=ignore pytest >/dev/null 2>&1 && python -m pytest -q -p no:cacheprovider /tests"

test-infra: comprobar-env ## Prueba la infraestructura: puertos, reparto, caída de una web, caché, MinIO, redes, alertas | make test-infra ENV=prod
	@URL="$$($(TF) output -raw url)" GRAFANA="$$($(TF) output -raw grafana)" bash scripts/test-infra.sh $(ENV)

##@ Provocar fallos (alta disponibilidad y alertas; en prod, más de 1 min avisa a Telegram)

# Nombres de las webs elegidas: WEB=2, WEB="1 3" o WEB=all (todas las del entorno)
WEBS = $$(if [ "$(WEB)" = all ]; then docker ps -a --filter name=^tracker-$(ENV)-web- --format '{{.Names}}' | sort; \
	else for w in $(WEB); do echo tracker-$(ENV)-web-$$w; done; fi)

stop-web: comprobar-env ## Para réplicas de la web: una, varias o todas (WEB=all) | make stop-web ENV=prod WEB=2   ·   WEB="1 3"   ·   WEB=all
	@echo "docker stop (WEB=$(WEB))"; docker stop $(WEBS)

start-web: comprobar-env ## Vuelve a arrancar réplicas paradas | make start-web ENV=prod WEB=2   ·   WEB=all
	@echo "docker start (WEB=$(WEB))"; docker start $(WEBS)

stop-cache: comprobar-env ## Para Redis: la web sigue funcionando desde PostgreSQL (solo prod) | make stop-cache ENV=prod
	docker stop tracker-$(ENV)-cache

start-cache: comprobar-env ## Vuelve a arrancar Redis (solo prod) | make start-cache ENV=prod
	docker start tracker-$(ENV)-cache

##@ Presentación

demo: ## Presentación paso a paso: enseña el código, lo demuestra y espera a Enter (Ctrl+C para salir) | make demo   ·   DESDE_CERO=1 (borra y recrea todo)   ·   SIN_PAUSAS=1 (ensayo)   ·   SIN_EDITOR=1   ·   SIN_NAVEGADOR=1
	@DESDE_CERO="$(DESDE_CERO)" SIN_PAUSAS="$(SIN_PAUSAS)" SIN_EDITOR="$(SIN_EDITOR)" SIN_NAVEGADOR="$(SIN_NAVEGADOR)" bash scripts/demo.sh
