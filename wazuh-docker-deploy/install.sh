#!/usr/bin/env bash
# Despliegue de Wazuh (single-node) en Docker a partir del repositorio oficial wazuh/wazuh-docker.
# Uso:   ./install.sh
# Opciones (variables de entorno):
#   WAZUH_VERSION=v4.14.10   tag estable del repo oficial
#   DASHBOARD_PORT=8443      puerto del panel web en el host
set -euo pipefail

WAZUH_VERSION="${WAZUH_VERSION:-v4.14.10}"
DASHBOARD_PORT="${DASHBOARD_PORT:-8443}"
REPO_URL="https://github.com/wazuh/wazuh-docker.git"
BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_DIR="$BASE_DIR/wazuh-docker"
NODE_DIR="$SRC_DIR/single-node"
CERTS_DIR="$NODE_DIR/config/wazuh_indexer_ssl_certs"

c_ok="\033[1;32m"; c_warn="\033[1;33m"; c_err="\033[1;31m"; c_info="\033[1;36m"; c_off="\033[0m"
paso() { echo -e "\n${c_info}==> $*${c_off}"; }
ok()   { echo -e "${c_ok}  ✔ $*${c_off}"; }
aviso(){ echo -e "${c_warn}  ! $*${c_off}"; }
error(){ echo -e "${c_err}  ✘ $*${c_off}" >&2; exit 1; }

# ---------------------------------------------------------------- 1. Requisitos
paso "1/7 Comprobando requisitos"
command -v git >/dev/null    || error "Falta git: sudo apt-get install -y git"
command -v curl >/dev/null   || error "Falta curl: sudo apt-get install -y curl"
command -v docker >/dev/null || error "Falta Docker: https://docs.docker.com/engine/install/ubuntu/"
docker compose version >/dev/null 2>&1 || error "Falta el plugin 'docker compose' (v2)"
docker info >/dev/null 2>&1 || error "Tu usuario no puede usar Docker. Ejecuta: sudo usermod -aG docker \$USER && newgrp docker  (y vuelve a lanzar ./install.sh)"
ok "git, curl, Docker y Docker Compose disponibles"

mem_mb=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
disk_gb=$(df -BG --output=avail "$BASE_DIR" | tail -1 | tr -dc '0-9')
[ "$mem_mb" -lt 3800 ] && aviso "Solo hay ${mem_mb} MB de RAM. Wazuh necesita al menos 4 GB." || ok "RAM: ${mem_mb} MB"
[ "$disk_gb" -lt 30 ] && aviso "Solo hay ${disk_gb} GB libres. Se recomiendan 50 GB o más." || ok "Disco libre: ${disk_gb} GB"

if docker ps --format '{{.Names}}' | grep -q 'single-node-wazuh'; then
  ok "Wazuh ya está en marcha: se omite la comprobación de puertos"
else
  for p in 1514 1515 55000 9200 "$DASHBOARD_PORT"; do
    if ss -tln 2>/dev/null | awk '{print $4}' | grep -qE "[:.]${p}\$"; then
      error "El puerto ${p} ya está en uso por otro servicio. Libéralo o, si es el del panel, usa otro: DASHBOARD_PORT=9443 ./install.sh"
    fi
  done
  ok "Puertos 1514, 1515, 55000, 9200 y ${DASHBOARD_PORT} libres"
fi

# ---------------------------------------------------------------- 2. Código oficial
paso "2/7 Descargando wazuh-docker ${WAZUH_VERSION} (versión estable)"
if [ -d "$SRC_DIR/.git" ]; then
  ok "Ya descargado en ./wazuh-docker (no se vuelve a clonar)"
else
  git -c advice.detachedHead=false clone --quiet --depth 1 -b "$WAZUH_VERSION" "$REPO_URL" "$SRC_DIR" \
    || error "No se pudo clonar ${REPO_URL} (${WAZUH_VERSION}). ¿Hay DNS/Internet?"
  ok "Clonado en ./wazuh-docker"
fi
[ -f "$NODE_DIR/generate-indexer-certs.yml" ] \
  || error "No existe single-node/generate-indexer-certs.yml. ¿Has usado la rama main? Borra ./wazuh-docker y usa un tag 4.x (WAZUH_VERSION=v4.14.10)."

# ---------------------------------------------------------------- 3. Puerto
paso "3/7 Panel web en el puerto ${DASHBOARD_PORT}"
cd "$NODE_DIR"
sed -i -E "s/- \"?[0-9]+:5601\"?/- ${DASHBOARD_PORT}:5601/" docker-compose.yml
grep -q -- "- ${DASHBOARD_PORT}:5601" docker-compose.yml || error "No se pudo fijar el puerto en docker-compose.yml"
ok "docker-compose.yml → ${DASHBOARD_PORT}:5601"

# ---------------------------------------------------------------- 4. Kernel
paso "4/7 Ajuste del kernel (vm.max_map_count)"
if [ "$(sysctl -n vm.max_map_count)" -lt 262144 ]; then
  sudo sysctl -w vm.max_map_count=262144 >/dev/null
  echo 'vm.max_map_count=262144' | sudo tee /etc/sysctl.d/99-wazuh.conf >/dev/null
  ok "vm.max_map_count=262144 (aplicado y permanente)"
else
  ok "Ya estaba ajustado ($(sysctl -n vm.max_map_count))"
fi

# ---------------------------------------------------------------- 5. Certificados
paso "5/7 Certificados TLS"
if [ -d "$CERTS_DIR/root-ca.pem" ]; then
  error "config/wazuh_indexer_ssl_certs/root-ca.pem es una CARPETA (se arrancó sin certificados). Ejecuta: cd wazuh-docker/single-node && docker compose down && sudo rm -rf config/wazuh_indexer_ssl_certs/* && cd ../.. && ./install.sh"
elif [ -f "$CERTS_DIR/root-ca.pem" ]; then
  ok "Ya existen, se reutilizan"
else
  docker compose -f generate-indexer-certs.yml run --rm generator \
    || error "Falló el generador de certificados (revisa el mensaje de arriba)"
  [ -f "$CERTS_DIR/root-ca.pem" ] || error "No se generaron los certificados"
  ok "Generados en config/wazuh_indexer_ssl_certs/"
fi

# ---------------------------------------------------------------- 6. Arranque
paso "6/7 Arrancando contenedores (la primera vez descarga ~2 GB)"
docker compose up -d
ok "Contenedores arrancados"

# ---------------------------------------------------------------- 7. Espera
paso "7/7 Esperando a que el panel esté listo (hasta 6 min)"
listo=0
for i in $(seq 1 72); do
  code=$(curl -sk -o /dev/null -w '%{http_code}' "https://localhost:${DASHBOARD_PORT}/app/login" || true)
  if [ "$code" = "200" ] || [ "$code" = "302" ]; then listo=1; break; fi
  if [ "$i" -eq 36 ]; then aviso "Tarda más de lo normal; reiniciando el dashboard…"; docker compose restart wazuh.dashboard >/dev/null; fi
  printf "."; sleep 5
done
echo

IP=$(hostname -I 2>/dev/null | awk '{print $1}')
if [ "$listo" -eq 1 ]; then
  echo -e "\n${c_ok}╔══════════════════════════════════════════════╗"
  echo -e "║   ✅ Wazuh está listo                         ║"
  echo -e "╚══════════════════════════════════════════════╝${c_off}"
else
  aviso "El panel aún no responde. Puede tardar unos minutos más."
  aviso "Revisa: cd wazuh-docker/single-node && docker compose logs --tail 50 wazuh.dashboard"
fi
echo -e "  🌐 URL:        https://${IP:-IP_DEL_SERVIDOR}:${DASHBOARD_PORT}"
echo -e "  👤 Usuario:    admin"
echo -e "  🔑 Contraseña: SecretPassword   ${c_warn}(¡cámbiala! ver README)${c_off}"
echo -e "  📁 Carpeta:    ${NODE_DIR}\n"
