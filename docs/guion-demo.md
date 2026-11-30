# Guion de la demo (`make demo`)

Qué decir en cada pantalla de `make demo DESDE_CERO=1`, entre Enter y Enter. Sale de una ejecución real del 28 nov. 2026: 3 min 23 s sin pausas; dev creado en 58 s y prod en 53 s.

**Cómo usarlo:** en cada parte hay cuatro bloques:
- **Qué se ve:** lo que sale en pantalla.
- **Qué decir:** las frases que hay que contar (la negrita, lo imprescindible).
- **Por qué así:** la herramienta elegida frente a las alternativas.
- **Si pregunta:** las preguntas probables, con su respuesta.

Sin `DESDE_CERO`, la parte 1 no sale y las demás se numeran desde el 1.

**Antes de empezar:**
- Internet, si se usa `DESDE_CERO`.
- Telegram abierto en el móvil.
- Grafana con la sesión iniciada en el navegador (`make grafana ENV=prod`).
- `make demo SIN_EDITOR=1` si VS Code da problemas.

**Pestañas que abre sola:** al empezar (y, con `DESDE_CERO`, en cuanto los entornos están creados), la demo abre en el navegador seis pestañas: la web de dev (`127.0.0.1:8100`) y la de prod (`8200`), el panel «Contenedores» de Grafana de dev (`3100`) y de prod (`3200`), las alertas de prod (`3200/alerting/list`) y Telegram Web. Con `SIN_NAVEGADOR=1` no las abre; en el ensayo (`SIN_PAUSAS=1`) tampoco.

---

## Portada

**Qué se ve:** el título, las piezas y el modo (desde cero o con los entornos levantados).

**Qué decir:**
> «Esta es la Práctica 2: la aplicación de la Práctica 1, un tracker de partidas de Pokémon hecho con FastAPI, PostgreSQL y Redis, **desplegada con Terraform y el provider de Docker, simulando la nube**. Le he añadido:
> - **un balanceador Nginx** que reparte entre **2 webs en dev y 3 en prod**, con **alta disponibilidad**;
> - **MinIO** para los ficheros estáticos, simulando Amazon S3;
> - **monitorización** con métricas, logs y **alertas a Telegram**.
>
> Hay **dos entornos que funcionan a la vez**, y todo se lanza con **`make`**.»

---

## 1 · Desde cero: borrar todo y volver a crearlo

**Qué se ve:**
1. Pide escribir `BORRAR`.
2. «dev destruido», «prod destruido».
3. `Contenedores: 0 · Redes: 0 · Volúmenes: 0`.
4. Al pulsar Enter: `Plan: 33 to add` y `dev creado en 58 s`; después `Plan: 36 to add` y `prod creado en 53 s`, con las direcciones de cada entorno.

**Qué hace por debajo:**
- `terraform destroy` en los dos entornos.
- Para cada entorno, `make init` → `make plan` → `make apply`.

**Qué decir mientras borra:**
> «Parto **de cero**: no queda ningún contenedor, red ni volumen del proyecto. Se han borrado también los datos: las partidas, que viven en **PostgreSQL**, y los dibujos, que viven en **MinIO**. **No hay nada creado a mano.**»

**Qué decir mientras crea:**
> «Terraform lo crea todo desde el código, con tres comandos de `make`:
> - **`init`** descarga el provider de Docker;
> - **`plan`** compara el código con lo que existe y propone qué hacer: **33 recursos en dev y 36 en prod**;
> - **`apply`** aplica **exactamente** ese plan.»
>
> «Prod tiene 3 más porque tiene **una web más y Redis** (imagen y contenedor). **El código es el mismo**: solo cambia el `terraform.tfvars`.»
>
> «Terraform no sigue el orden del fichero: deduce un **grafo de dependencias**.
> 1. Primero, redes, volúmenes e imágenes.
> 2. PostgreSQL, y **espera a que esté sana**.
> 3. `preparar-db` crea las tablas **una sola vez**.
> 4. Las webs.
> 5. En paralelo, MinIO y `subir-sprites`, que descarga y sube los **2050 dibujos**.
> 6. Nginx, que necesita saber cómo se llaman las webs.
> 7. La monitorización.
>
> Si un script de inicialización falla, una **`postcondition` para el despliegue**.»

**Por qué así:**
- **Terraform frente a Docker Compose** (lo de la P1): Terraform guarda un **estado**, enseña un **plan** antes de cambiar nada, separa entornos con módulos y variables, y es lo mismo que se usa en la nube real.
- **Contenedores de un solo uso para inicializar, en lugar de que cada web lo haga al arrancar:** con 3 réplicas, competirían por crear las mismas tablas.

**Si pregunta:**
- *«¿Por qué 33 y 36?»* → «Recursos por módulo: 5 redes, volúmenes, imágenes y contenedores. Prod suma la web 3 y Redis, imagen y contenedor.»
- *«¿Por qué prod tarda menos?»* → «Dev ya descargó las imágenes comunes y Docker las reutiliza.»
- *«¿Dónde quedan los datos?»* → «En volúmenes de Docker: PostgreSQL para las partidas y MinIO para los dibujos. Por eso `destroy` los borra.»

---

## 2 · El código: módulos reutilizables y un tfvars por entorno

**Qué se ve:**
- La lista de módulos.
- El bloque `module "web"` de `envs/prod/main.tf`.
- El `diff` entre los dos `terraform.tfvars`.

**Qué decir:**
> «El código está dividido en **7 módulos**, uno por pieza: red, base_datos, web, cache, balanceador, storage y monitorizacion. Un módulo es una pieza **con huecos** (variables) que **no sabe si es dev o prod**.»
>
> «Este es el `main.tf` del entorno: **no crea contenedores, llama a los módulos y les pasa valores**. El de dev es **idéntico**.»
>
> Señalando las líneas:
> - «`source`: qué módulo uso.»
> - «`prefijo`: todo se llama `tracker-prod-…`, para que dev y prod no choquen.»
> - «`module.red.frontend`, `module.base_datos.host`: **la salida de un módulo es la entrada de otro**. De ahí deduce Terraform el orden.»
> - «`db_password`: las contraseñas vienen de `secrets.auto.tfvars`, que **no va a Git**, y son `sensitive`: el plan nunca las enseña.»
> - «`replicas`: el número de webs, que dentro del módulo se convierte en `count`.»
> - «`cache_host … ? … : ""`: un si / si no; si hay caché, le paso a la web dónde está Redis.»
>
> «Y este `diff` es **la única diferencia entre dev y prod**:
> - **3 webs** (dev: 2);
> - **caché sí**;
> - **documentación de la API apagada**;
> - **puertos 8200 / 3200**;
> - **Telegram activado**.
>
> Para pasar a 4 webs **no toco ningún módulo**: cambio un número aquí.»

**Cómo viaja un valor:** `terraform.tfvars` (`replicas_web = 3`) → `variables.tf` del entorno → `main.tf` del entorno (`replicas = var.replicas_web`) → `variables.tf` del módulo → `main.tf` del módulo (`count = var.replicas`) → 3 contenedores.

**Si pregunta:**
- *«¿Por qué módulos?»* → «Para no repetir código: si corrijo el módulo `web`, se corrige en los dos entornos.»
- *«¿Qué son los `.tf`?»* → «Terraform lee todos los `.tf` de una carpeta como uno solo. `variables.tf` son las entradas, `main.tf` lo que se crea, `outputs.tf` las salidas.»
- *«¿Dónde están las contraseñas?»* → «En `secrets.auto.tfvars`, en `.gitignore`. En Git hay un `.example` con valores inventados. Y el estado de Terraform, que las guarda en claro, tampoco se sube.»

---

## 3 · Lo desplegado: contenedores, redes y puertos

**Qué se ve:** `docker ps` de prod (12 contenedores en marcha), las 5 redes con `internal` y quién está en cada una, y el código de `internal = true`.

**Recorrido:** contenedores → estado → puertos → redes → internas → código → cierre.

**1. La tabla de contenedores**
> «Esto es lo que hay desplegado en producción: **12 contenedores en marcha**: Nginx, tres webs, PostgreSQL, Redis, MinIO y cinco de monitorización. Hay otros dos que no salen porque son de **un solo uso**: uno prepara la base de datos y otro sube los dibujos, y ya han terminado.»
>
> «**Nginx** es la puerta de entrada a la aplicación: todo pasa por él y reparte. Las **tres webs** son copias de la aplicación: entregan la interfaz al navegador, atienden la API y son **las únicas que hablan con la base de datos y la caché**.»

**2. La columna del estado**
> «`healthy` significa que Docker comprueba cada pocos segundos que el contenedor responde. Los que solo ponen `Up` están en marcha, pero no tienen esa comprobación: en MinIO, Loki y Alloy, porque sus imágenes no traen herramientas para hacerla, y en Telegraf no la definí.»

**3. Los puertos (señalar las dos flechas)**
> «**Solo dos contenedores tienen flecha**: **Nginx en el 8200** y **Grafana en el 3200**. Son las **dos únicas puertas** desde fuera, y en `127.0.0.1`: solo se entra desde este ordenador. El resto, como las webs en el 8000 o PostgreSQL en el 5432, escuchan **dentro de Docker**, pero no están publicados. Entre ellos se hablan sin publicar nada, por estar en la misma red.»

**4. Las redes**
> «Hay **cinco redes**, una por función, y **un contenedor solo ve a los que comparten red con él**.
> - **frontend:** Nginx y las webs; por aquí reparte las peticiones.
> - **backend:** las webs, PostgreSQL y Redis; **solo las webs llegan a los datos**.
> - **almacenamiento:** Nginx y MinIO, para servir los dibujos.
> - **monitorizacion:** las cinco herramientas, apartadas de la aplicación.
> - **grafana:** solo Grafana.
>
> **Nginx no está en backend**: es la puerta de entrada y **no puede llegar a la base de datos**.»

**5. La columna `internal`**
> «**Backend, almacenamiento y monitorización son internas**: no tienen salida a internet. **Frontend y grafana no lo son**, porque por ellas Nginx y Grafana publican su puerto (en una red interna Docker no lo publica), y además Grafana necesita salir para mandar las alertas a Telegram. Si le hubiera dado salida a toda la monitorización, la habrían tenido también Telegraf y Alloy, que tienen **acceso a Docker**.»

**6. El código**
> «Así se declara una red interna: `internal = true`. `var.prefijo` es `tracker-prod`; el mismo código crea en dev las redes `tracker-dev`.»

**7. Cierre**
> «Dev es igual, con dos webs, sin Redis y en los puertos 8100 y 3100. Cada entorno tiene sus propias redes, así que **los dos funcionan a la vez sin verse**.»

**Tres ideas que no pueden faltar:** solo dos puertas hacia fuera; cada contenedor solo ve a los de su red (Nginx no llega a la base de datos); las redes internas no tienen salida a internet.

**Las tres comunicaciones:** misma red para hablarse; `internal = false` para salir; puerto publicado para que entren desde fuera.

**Cómo se comunica cada uno:**

| De → a | Dirección | Por |
|---|---|---|
| Navegador → Nginx | `127.0.0.1:8200` → puerto 80 | puerto publicado |
| Nginx → webs | `tracker-prod-web-N:8000` (por nombre) | red frontend |
| Nginx → MinIO | `tracker-prod-minio:9000` | red almacenamiento |
| Webs → PostgreSQL / Redis | `:5432` / `:6379` | red backend |
| Prometheus → Telegraf | `:9273/metrics` cada 15 s | red monitorizacion |
| Alloy → Loki | `:3100` (envía los logs) | red monitorizacion |
| Grafana → Prometheus / Loki | `:9090` / `:3100` | red monitorizacion |
| Grafana → Telegram | internet (salida) | red grafana |
| Telegraf / Alloy → Docker | socket `/var/run/docker.sock` | fichero montado |

**Si pregunta (no decirlo si no pregunta):**
- *«¿Por qué Grafana tiene red propia?»* → «Para publicar su puerto y salir a Telegram sin dar internet al resto de la monitorización, sobre todo a Telegraf y Alloy, que tienen el socket de Docker.»
- *«¿Cómo llega Nginx a las webs si no publican puertos?»* → «Por la red `frontend`, usando su nombre. Publicar solo hace falta para entrar desde fuera de Docker.»
- *«¿Hay algún punto débil?»* → «Sí: `frontend` no es interna, así que las webs tienen salida a internet sin necesitarla. No se puede entrar en ellas, pero lo arreglaría con una red interna solo entre Nginx y las webs.»
- *«¿Por qué `127.0.0.1` y no `0.0.0.0`?»* → «Con `0.0.0.0` entraría cualquiera de mi red. En un servidor real, solo Nginx iría a `0.0.0.0` (80/443) y Grafana seguiría cerrado, por túnel SSH o VPN.»

---

## 4 · Nginx: única puerta y reparto round-robin

**Qué se ve:**
- El bloque `upstream webs` de la plantilla.
- 6 peticiones: `web-3, web-1, web-2, web-3, web-1, web-2`.

**Qué es el fichero que se abre:** `nginx.conf.tftpl` es la **plantilla** de la configuración de Nginx (`.tftpl` = *Terraform template*). `${w}` pone un valor y `%{ for … }` repite líneas. Terraform la rellena y mete el resultado dentro del contenedor; en prod quedan tres líneas `server tracker-prod-web-N:8000`.

**Sobre el orden de las 6 peticiones:** puede salir 1-2-3, 3-1-2 o 3-2-1 según por dónde vaya el turno y las peticiones intercaladas. Lo que hay que señalar es que **cada web responde 2 de las 6**.

**Qué decir:**

**① Al abrirse el fichero:**
> «**Nginx es el intermediario** entre el navegador y las webs. El navegador entra por el **puerto 8200** de mi ordenador, que Docker conecta con el **puerto 80** de Nginx. Nginx elige una web, le pide la respuesta y se la devuelve al navegador, **que nunca habla directamente con las webs**.»
>
> «Esto es la **plantilla** de su configuración. **Terraform la rellena**: este bucle escribe **una línea `server` por cada web**: 2 en dev y 3 en prod. Si pongo 4 réplicas, salen 4 líneas **sin tocar el fichero**.»

**② Señalando `upstream`:**
> «`upstream webs` es el grupo de webs. Como no indico ninguna política, usa **round-robin: reparte por turnos**.»
>
> «`max_fails` y `fail_timeout` sirven para la alta disponibilidad, que se ve en el siguiente punto.»

**③ Señalando las 6 peticiones:**
> «Hago 6 peticiones y miro la cabecera `X-Instancia`: **cada web responde 2**. Así se ve **en qué instancia he caído**, como pide el enunciado; en la página sale la etiqueta «Instancia: …».»

**④ Por qué esta herramienta y esta política:**
> «Elegí **Nginx** porque reparte **y además sirve los dibujos** desde MinIO, con una sola puerta.»
>
> «Uso **round-robin** porque las peticiones son cortas y parecidas, las webs son iguales y no guardan nada propio.»

**Por qué así:**
- **Nginx frente a HAProxy:** HAProxy reparte muy bien y comprueba las webs por su cuenta, pero **no sirve ficheros**: para los dibujos habría hecho falta además un Nginx. Con Nginx hay **una sola puerta** que hace las dos cosas.
- **Nginx frente a Traefik:** Traefik se configura leyendo el **socket de Docker** (control total) para algo que **ya hace Terraform**.
- **Round-robin frente a `least_conn`:** las peticiones son cortas y parecidas, y las réplicas iguales; `least_conn` (a la menos ocupada) daría lo mismo con esta carga. **En producción real usaría `least_conn`**, que es una línea.
- **Frente a `ip_hash`:** solo hace falta si la web guarda sesiones en memoria, y esta app **no guarda nada en cada web** (sin estado). Además, todas las pruebas desde un ordenador irían a la misma web.

**Si pregunta:**
- *«¿Cómo llega Nginx a las webs si no publican puertos?»* → «Por la red `frontend`, usando su nombre: el DNS interno de Docker lo traduce a su IP. Publicar solo sirve para entrar desde fuera de Docker.»
- *«¿Y si una web cambia de IP al recrearse?»* → «`resolve` y `resolver 127.0.0.11 valid=10s`: Nginx vuelve a preguntar la IP cada 10 s.»

---

## 5 · Alta disponibilidad: se cae una web y nadie lo nota

**Qué se ve:**
- `proxy_next_upstream` y `restart = "unless-stopped"` / `must_run = false`.
- `make stop-web WEB=2`.
- 9 peticiones: todas `200`, alternando `web-3` y `web-1`.

**Qué decir:**
> «Tumbo `web-2` y hago 9 peticiones: **todas responden 200**, alternando web-1 y web-3. **El usuario no nota nada.**»
>
> «Nginx gratuito no vigila las webs por su cuenta: se entera **al mandarles una petición**. Por eso tres cosas:
> - **`proxy_next_upstream`:** si la web falla, **reintenta en otra**;
> - **`proxy_connect_timeout 2s`:** no espera los 60 s que vienen por defecto;
> - **`max_fails=2 fail_timeout=10s`:** tras 2 fallos, la aparta 10 s.»
>
> «`restart = "unless-stopped"`: si una web **se cae sola**, Docker la vuelve a arrancar.»
>
> «`must_run = false`: lo descubrimos probando. Con el valor por defecto, **un `terraform plan` borraba un contenedor parado**. Ahora se respeta.»
>
> «**`web-2` se queda parada a propósito**: en 2-4 minutos llegará la alerta a Telegram.»

**Por qué no se reintenta con 503:** es la respuesta de la app cuando falla la base de datos, que es común a todas las webs. Reintentar no arreglaría nada.

**Si pregunta:**
- *«¿Y si se cae la base de datos?»* → «La app responde 503 y la página dice «BD caída»; la alerta «Servicio caído» avisa. La alta disponibilidad de esta práctica es la de las webs, como pide el enunciado.»
- *«¿Es alta disponibilidad real?»* → «Dentro de una máquina, sí. Si cae la máquina, cae todo: la real necesita varias máquinas. Está en las limitaciones.»

---

## 6 · Caché compartida (Redis, solo prod)

**Qué se ve:**
- `module "cache"` con `count = var.cache_activada ? 1 : 0`.
- Dos lecturas: `MISS` en `web-1` y `HIT` en `web-3`.

**Qué decir:**
> «`count = var.cache_activada ? 1 : 0`: **en prod se crea 1 Redis y en dev 0**, con el mismo código.»
>
> «Leo dos veces el equipo de una partida de prueba: la primera es **MISS en web-1** (no estaba, se lee de PostgreSQL y se guarda en Redis); la segunda es **HIT en web-3** (ya estaba). **Webs distintas, misma caché**: todas usan el mismo Redis, por la red `backend`.»
>
> «Al modificar el equipo, la web borra esa entrada y vale para todas. **Si Redis se cae, la web sigue** desde PostgreSQL (`X-Cache: DEGRADED`).»
>
> «Redis tiene **contraseña** (`sensitive`) y **no guarda nada en disco**: es una caché.»

**Si pregunta:**
- *«¿Por qué no una caché en memoria de cada web?»* → «Cada web tendría la suya: el mismo dato calculado tres veces y, al cambiarlo, habría que avisar a las tres.»
- *«¿Cuánto dura en caché?»* → «30 s el equipo y 1 hora los catálogos (`X-Cache-TTL`).»

---

## 7 · Dibujos (sprites) en MinIO, a través de Nginx y solo para leer

**Qué se ve:**
- `location /sprites/` con `limit_except GET`.
- La política del bucket (`s3:GetObject`).
- `GET 25.png → 200 image/png` · `PUT 403` · `DELETE 403` · `listar 403`.

**Qué decir:**
> «Los *sprites* son los **dibujos de los Pokémon**: 2050 PNG, normal y variocolor. Son los **ficheros estáticos** de la app.»
>
> «No están en las webs: están en **MinIO**, que **simula Amazon S3**. Hay una sola copia para todas las réplicas, y las webs no guardan nada.»
>
> «Nginx manda **`/sprites/…` a MinIO** (la regla más concreta) y lo demás a las webs. Es la misma ruta que ya pedía el navegador en la P1: **la app no ha cambiado**.»
>
> «Solo lectura **en dos capas**:
> - **Nginx:** `limit_except GET` → un `PUT` o un `DELETE` dan 403 sin llegar a MinIO;
> - **la política del bucket:** solo `s3:GetObject`, leer un dibujo por su nombre; listar da 403.»
>
> «MinIO **no publica puertos** y está en `almacenamiento`. Los dibujos los subió **una vez** `subir-sprites`, el script de inicialización, con `boto3`, el cliente oficial de AWS: **el mismo código serviría contra Amazon S3**.»

**Por qué así:**
- **MinIO frente a un volumen compartido:** el enunciado prefiere MinIO, y un volumen no simula S3.
- **La imagen de Chainguard:** la oficial `minio/minio` **ya no se publica en Docker Hub**. Usé la que compila Chainguard desde el código de MinIO, fijada por su huella `@sha256`. Descartadas: imágenes congeladas o de terceros, y otros S3 que no son MinIO.

**Si pregunta:**
- *«¿De dónde salen los dibujos?»* → «Del repositorio público PokeAPI/sprites. Se descargan una vez y quedan en el volumen de MinIO; si se repite, «subidos: 0».»
- *«¿Por qué no en el repositorio?»* → «Son de Pokémon (propiedad intelectual ajena), y el enunciado pide simular S3.»

---

## 8 · Monitorización: métricas (Telegraf → Prometheus) y logs (Alloy → Loki) en Grafana

**Qué se ve:**
- La configuración de Telegraf (`[[inputs.docker]]`, filtro por `tracker-prod-*`).
- La de Alloy (`discovery.docker`).
- «Prometheus tiene CPU y memoria de 13 contenedores»: los 12 en marcha más uno de un solo uso que acaba de terminar (sus datos siguen unos minutos).
- Se abre Grafana en el navegador.

**Qué decir:**
> «La monitorización tiene **dos cadenas**:
> - **Métricas:** **Telegraf** recoge el estado, la CPU y la memoria de cada contenedor y **Prometheus** las guarda 7 días.
> - **Logs:** **Alloy** recoge los logs de cada contenedor y **Loki** los guarda 7 días.
>
> **Grafana** enseña las dos cosas y avisa.»
>
> «Telegraf y Alloy **preguntan al motor de Docker por su API** (el socket), como `docker stats` y `docker logs -f`. Solo miran los contenedores **de su entorno** (`tracker-prod-*`).»
>
> «**Prometheus va a pedir** las métricas a Telegraf cada 15 s (*pull*); **Alloy empuja** los logs a Loki (*push*).»
>
> En Grafana: «panel **Contenedores**: CPU, memoria y logs. Elijo `web-2` en el desplegable: **sus líneas se cortan y deja de escribir logs**, porque está parada.»
>
> «**Todo está creado desde el código** (*provisioning*): fuentes, panel y alertas. Grafana solo en `127.0.0.1`, con contraseña, sin acceso anónimo ni registro.»

**Por qué así:**
- **Telegraf frente a cAdvisor (lo más importante de explicar):** cAdvisor es el estándar, pero mide mirando las carpetas de la máquina donde viven los contenedores. Con **Docker Desktop + WSL hay dos máquinas**: Terraform pide desde Ubuntu y los contenedores viven en `docker-desktop`. Docker le presta a cAdvisor las carpetas **de Ubuntu**, vacías, y **no veía ningún contenedor**: Prometheus no tenía datos aunque cAdvisor estuviera *healthy*. Telegraf **pregunta a la API** de Docker, y eso sí llega. **En un servidor Linux usaría cAdvisor + `node-exporter`.**
- **Prometheus + Grafana frente a ELK:** ELK son tres piezas pesadas (1-2 GB de RAM por entorno solo Elasticsearch) y no mide CPU ni memoria por sí solo.
- **Loki frente a Elasticsearch:** Loki solo indexa la etiqueta `container_name`, no cada palabra: unos 70 MiB. La misma etiqueta que las métricas, así que filtro igual en las dos.
- **Alloy frente a Promtail:** Promtail está retirado; Alloy es el recolector oficial de Loki.

**Si pregunta:**
- *«¿Por qué Telegraf y Alloy pueden usar el socket y Traefik no?»* → «Medir y leer logs es su trabajo; Traefik lo quería para algo que ya hacía Terraform. Y están encerrados: red interna sin internet, sin puertos, sin *root* y solo con el grupo del socket (`group_add`).»
- *«¿Por qué `group_add`?»* → «El socket solo deja usarlo a *root* y a su grupo. En lugar de hacerlos *root*, les doy solo ese grupo. El número lo calcula el Makefile, porque cambia en cada ordenador.»

---

## 9 · Alertas: Grafana → Telegram (solo prod)

**Qué se ve:**
- La regla `web-caida` (`unless`).
- El bloque `dynamic "upload"` de Telegram.
- «MIRA EL MÓVIL».
- `make start-web WEB=2`.

**Qué decir:**
> «Hay **4 reglas**, las mismas en dev y prod:
> - **web caída** y **servicio caído** (Nginx, BD, MinIO, Redis);
> - **CPU alta:** 80 % de un núcleo durante 2 min;
> - **errores 5xx:** más de 10 en 5 min, **contados en los logs con Loki**.»
>
> «**Web caída pasa lista**: la lista de webs que deberían estar (sale de `replicas_web`) **menos** las que Telegraf ve. Lo que queda es la caída, **con su nombre**.»
>
> «**Telegram solo en prod**: `telegram_activado` en el `tfvars`, y con `dynamic` el bloque **ni existe en dev**. Dev se rompe a menudo por las pruebas y acabaría ignorando los avisos.»
>
> «El token y el chat son `sensitive`. Grafana **sale** a internet por su red: **no se abre ningún puerto**.»
>
> **Enseñar el móvil:** «🔴 Problemas (1) · tracker-prod-web-2 no está en marcha». Después: «la vuelvo a arrancar; en unos 5 minutos llega ✅ Resuelto».

**Por qué tarda 2-4 min:** recogida (~25 s) + evaluación cada 30 s + 1 min de confirmación + 30 s para agrupar. **Evita falsas alarmas** por un reinicio de segundos.

**Por qué así:**
- **Alertas de Grafana frente a Alertmanager:** Grafana ya está, y Alertmanager sería una pieza más que configurar.
- **Telegram:** solo necesita salida a internet y un bot.

**Si pregunta:**
- *«¿Y si se cae y vuelve en 30 s?»* → «No avisa, por el minuto de espera. Para eso añadiría una regla de reinicios; está en las mejoras futuras.»

---

## 10 · Resumen

**Qué decir** (leyendo la pantalla):
> - «**Una sola puerta:** Nginx en `127.0.0.1`, round-robin entre 2 y 3 webs.»
> - «**Alta disponibilidad:** reintento en otra web, apartar la caída y reinicio automático.»
> - «**Datos:** PostgreSQL y Redis en red interna; dibujos en MinIO, de solo lectura.»
> - «**Monitorización:** métricas, logs y alertas a Telegram en prod.»
> - «**Seguridad:** 5 redes por función, secretos fuera de Git, sin *root*, imágenes fijadas.»
> - «**Infraestructura como código:** 7 módulos, un `tfvars` por entorno, `make` para todo y `plan` antes de cada cambio.»
>
> «**Gracias.** El README tiene la instalación, los diagramas y las salidas de las pruebas, y `docs/` el diario de todo el desarrollo.»

---

## Al final, fuera de la demo: tumbar la caché y todas las webs

Para enseñárselo al profesor a mano, en la terminal, después del resumen. **En prod** (o en dev sin caché). Comprobado en dev el 29 nov.

**1. Tumbar la caché (solo prod):**
```
make stop-cache ENV=prod
```
> «Paro Redis. La web **sigue funcionando** leyendo de PostgreSQL: la página dice **«Caché: caída»** y las respuestas llevan `X-Cache: DEGRADED`. Si dura más de un minuto, llega a Telegram la alerta **«Servicio caído: tracker-prod-cache»**.»

```
make start-cache ENV=prod
```

**2. Tumbar todas las webs:**
```
make stop-web WEB=all ENV=prod
```
> «Ahora paro **las tres**. Nginx ya no tiene a quién mandar las peticiones y responde **502 (Bad Gateway)**: la aplicación cae. Pero los **dibujos siguen respondiendo 200**, porque van a MinIO y no pasan por las webs. En un minuto llega la alerta con **las tres webs**, cada una con su nombre.»

```
make start-web WEB=all ENV=prod
```
> «Las vuelvo a arrancar. Nginx tarda **unos 10 segundos** en volver a usarlas, porque las tenía apartadas (`fail_timeout=10s`). Después, todo responde 200 y llega «Resuelto».»

**Otras formas:** `make stop-web WEB=2` (una), `make stop-web WEB="1 3"` (varias) y lo mismo con `start-web`.

**Lo que demuestra:** la alta disponibilidad tiene un límite (si caen todas, cae el servicio), la caché es una mejora y no una dependencia, y la monitorización avisa en los dos casos.

---

## Si piden una consulta en Grafana

```
make consultas ENV=prod
```
Saca 21 consultas listas para copiar (11 de Prometheus y 10 de Loki), con el entorno ya puesto: contenedores en marcha, CPU, memoria, reinicios; logs de Nginx, 404, 5xx, dibujos, errores de las webs, base de datos y el reparto entre webs. Pegarlas en Grafana → Explore → elegir la fuente → editor en «Code» → Run query.

