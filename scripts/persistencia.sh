#!/usr/bin/env bash
# Prueba de persistencia de un servicio con volumen, en dos pasos:
#
#   make borrar  ENV=dev SERVICIO=db   → foto de «antes» y borra el CONTENEDOR (docker stop + docker rm).
#                                         El VOLUMEN no se toca.
#   make recrear ENV=dev SERVICIO=db   → Terraform crea un contenedor nuevo, solo ese recurso (-target),
#                                         conectado al mismo volumen, y foto de «después».
#
# Entre los dos se puede enseñar que el contenedor ya no existe y el volumen sí (make ps, docker volume ls).
# Parar y arrancar no demostraría nada: un contenedor parado conserva sus ficheros aunque no tenga volumen.
set -euo pipefail

ACCION="$1"
ENV="$2"
SERVICIO="$3"
P="tracker-$ENV"
C="$P-$SERVICIO"
V="$P-$SERVICIO-datos"
TF="terraform -chdir=terraform/envs/$ENV"
AYUDANTE="alpine:3.20" # contenedor de usar y tirar para mirar dentro del volumen (MinIO y Loki no tienen shell)

case "$SERVICIO" in
  db)         RECURSO="module.base_datos.docker_container.db" ;;
  minio)      RECURSO="module.storage.docker_container.minio" ;;
  prometheus) RECURSO="module.monitorizacion.docker_container.prometheus" ;;
  loki)       RECURSO="module.monitorizacion.docker_container.loki" ;;
  *) echo "SERVICIO debe ser db, minio, prometheus o loki (has puesto '$SERVICIO')"; exit 1 ;;
esac

docker volume inspect "$V" >/dev/null 2>&1 || { echo "No existe el volumen $V: ¿está desplegado $ENV?"; exit 1; }

foto() {
  echo "  contenedor: $(docker inspect -f '{{.Id}}' "$C" | cut -c1-12), creado $(docker inspect -f '{{.Created}}' "$C" | cut -c1-19 | tr T ' ')"
  docker run --rm -v "$V:/datos:ro" "$AYUDANTE" \
    sh -c 'echo "  volumen: $(find /datos -type f | wc -l) ficheros, $(du -sh /datos | cut -f1)"'
  case "$SERVICIO" in
    db)
      # Las variables se leen dentro del contenedor: la contraseña no pasa por aquí
      echo "  partidas guardadas: $(docker exec "$C" sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -tAc "select count(*) from runs"')"
      ;;
    minio)
      # Nginx tarda unos segundos en volver a encontrar a MinIO recreado (resolve, valid=10s)
      url="$($TF output -raw url)"
      for _ in $(seq 15); do
        codigo="$(curl -s -o /dev/null -m 3 -w '%{http_code}' "$url/sprites/25.png" || true)"
        [ "$codigo" = 200 ] && break
        sleep 1
      done
      echo "  dibujo $url/sprites/25.png: $codigo"
      ;;
    prometheus | loki)
      echo "  (en Grafana, las gráficas y los logs de antes de borrarlo deben seguir ahí)"
      ;;
  esac
}

case "$ACCION" in
  borrar)
    docker inspect "$C" >/dev/null 2>&1 || { echo "$C ya está borrado. Para recrearlo: make recrear ENV=$ENV SERVICIO=$SERVICIO"; exit 1; }
    if [ "$(docker inspect -f '{{.State.Running}}' "$C")" = true ]; then
      echo "== Antes"
      foto
    fi
    echo
    echo "== Borrando el contenedor $C (el volumen $V se queda)"
    echo "docker stop $C"; docker stop "$C" >/dev/null
    echo "docker rm $C";   docker rm "$C" >/dev/null
    echo
    echo "  contenedor: $(docker ps -a -q --filter "name=^$C\$" | grep -q . && echo 'sigue (?)' || echo 'ya no existe')"
    echo "  volumen:    $V sigue existiendo"
    echo
    echo "Para recrearlo sobre el mismo volumen: make recrear ENV=$ENV SERVICIO=$SERVICIO"
    ;;
  recrear)
    if docker inspect "$C" >/dev/null 2>&1; then
      echo "$C ya existe: primero, make borrar ENV=$ENV SERVICIO=$SERVICIO"
      exit 1
    fi
    echo "== Terraform lo vuelve a crear (solo $RECURSO)"
    echo "   Revisa el plan: «1 to add, 0 to change, 0 to destroy» y escribe yes."
    echo "   El aviso de -target es normal: se aplica solo este recurso."
    $TF apply -target="$RECURSO" || {
      echo "No se ha aplicado: $C sigue borrado. Vuelve a lanzar make recrear ENV=$ENV SERVICIO=$SERVICIO"
      exit 1
    }
    echo
    echo "== Después"
    foto
    echo
    echo "Contenedor nuevo (otro id), mismo volumen: los datos siguen."
    ;;
  *)
    echo "Acción desconocida: $ACCION (borrar o recrear)"; exit 1 ;;
esac
