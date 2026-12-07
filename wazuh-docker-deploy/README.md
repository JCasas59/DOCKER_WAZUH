<div align="center">

# 🦉 Wazuh en Docker · despliegue en un comando

**SIEM y XDR open source (manager + indexer + dashboard) en un solo servidor**

![Wazuh](https://img.shields.io/badge/Wazuh-4.14.10-3595F9?style=for-the-badge)
![Docker](https://img.shields.io/badge/Docker-Compose%20v2-2496ED?style=for-the-badge&logo=docker&logoColor=white)
![Ubuntu](https://img.shields.io/badge/Ubuntu-22.04%20%7C%2024.04-E95420?style=for-the-badge&logo=ubuntu&logoColor=white)
![Modo](https://img.shields.io/badge/Modo-single--node-success?style=for-the-badge)

[🚀 Instalación](#-instalación-rápida) ·
[✅ Requisitos](#-requisitos) ·
[🔐 Acceso](#-acceso) ·
[🔑 Contraseñas](#-cambiar-las-contraseñas-por-defecto) ·
[🧰 Uso diario](#-uso-diario) ·
[🩺 Problemas](#-solución-de-problemas)

</div>

---

## 📌 Qué es esto

Un script, `install.sh`, que despliega **Wazuh** con el repositorio **oficial** [`wazuh/wazuh-docker`](https://github.com/wazuh/wazuh-docker) y evita los errores típicos:

| ⚠️ Error típico | ✅ Qué hace `install.sh` |
|---|---|
| Clonar la rama `main`, que es de **desarrollo** (5.x) | Clona siempre el **tag estable** `v4.14.10` |
| Usar la carpeta equivocada (`wazuh-agent`, `multi-node`) | Usa `single-node`, que monta el servidor completo |
| El indexer no arranca por `vm.max_map_count` | Ajusta el kernel y lo deja permanente |
| Arrancar sin certificados (se crean carpetas vacías) | Genera los certificados **antes** de arrancar y detecta ese fallo |
| El 443 ya está ocupado (p. ej. por OpenVAS) | Publica el panel en el **8443** (configurable) |
| *"Wazuh dashboard server is not ready yet"* | Espera a que esté listo y reinicia el panel si se queda atascado |

### 🏗️ Arquitectura

```mermaid
flowchart LR
    A1([💻 Agentes<br/>Windows · Linux · macOS]) -->|1514 / 1515| M[wazuh.manager<br/>análisis y reglas]
    S([📡 Syslog]) -->|514/udp| M
    M -->|alertas| I[(wazuh.indexer<br/>OpenSearch)]
    D[wazuh.dashboard] -->|consultas| I
    D -->|API 55000| M
    U([👤 Navegador]) -->|HTTPS 8443| D
```

---

## ✅ Requisitos

| Recurso | Mínimo | Recomendado | Comprobar |
|---|---|---|---|
| 🐧 Sistema | Linux con Docker | Ubuntu 22.04 / 24.04 | `cat /etc/os-release` |
| 🐳 Docker | Docker + Compose **v2** | Última versión | `docker compose version` |
| 🧠 RAM | 4 GB | 8 GB (16 GB si compartes servidor) | `free -h` |
| 💾 Disco libre | 30 GB | 50 GB o más (las alertas crecen) | `df -h /` |
| 🔌 Puertos libres | 1514, 1515, 514/udp, 55000, 9200, 8443 | — | `sudo ss -tlnp` |
| 🔧 Permisos | `sudo` (solo para el ajuste del kernel) | — | — |

<details>
<summary>💡 <b>Mi usuario no puede usar Docker</b> (<code>permission denied</code>)</summary>

```bash
sudo usermod -aG docker $USER
newgrp docker
docker ps
```
</details>

<details>
<summary>💡 <b>Ubuntu solo usa la mitad de mi disco</b></summary>

```bash
sudo vgs                                              # si "VFree" > 0, hay espacio sin usar
sudo lvextend -r -l +100%FREE /dev/ubuntu-vg/ubuntu-lv
df -h /
```
</details>

---

## 🚀 Instalación rápida

```bash
git clone https://github.com/TU_USUARIO/wazuh-docker-deploy.git
cd wazuh-docker-deploy
chmod +x install.sh
./install.sh
```

Al terminar verás algo así:

```text
╔══════════════════════════════════════════════╗
║   ✅ Wazuh está listo                         ║
╚══════════════════════════════════════════════╝
  🌐 URL:        https://192.168.1.50:8443
  👤 Usuario:    admin
  🔑 Contraseña: SecretPassword   (¡cámbiala! ver README)
```

### ⚙️ Opciones

| Variable | Por defecto | Ejemplo |
|---|---|---|
| `DASHBOARD_PORT` | `8443` | `DASHBOARD_PORT=443 ./install.sh` |
| `WAZUH_VERSION` | `v4.14.10` | `WAZUH_VERSION=v4.14.10 ./install.sh` |

> [!NOTE]
> El script se puede ejecutar varias veces sin problema: lo que ya está hecho (descarga, certificados, ajuste del kernel) se reutiliza.

<details>
<summary>🛠️ <b>Prefiero hacerlo a mano, sin script</b></summary>

```bash
git clone https://github.com/wazuh/wazuh-docker.git -b v4.14.10
cd wazuh-docker/single-node

# Panel en el 8443 (opcional, si el 443 está ocupado)
sed -i 's/- 443:5601/- 8443:5601/' docker-compose.yml

# Kernel (obligatorio, una vez)
sudo sysctl -w vm.max_map_count=262144
echo 'vm.max_map_count=262144' | sudo tee /etc/sysctl.d/99-wazuh.conf

# Certificados (obligatorio, una vez y ANTES de arrancar)
docker compose -f generate-indexer-certs.yml run --rm generator

# Arrancar
docker compose up -d
```
Los avisos `is not a commit` y `detached HEAD` al clonar son normales.
</details>

---

## 🔐 Acceso

| | |
|---|---|
| 🌐 **URL** | `https://<IP_DEL_SERVIDOR>:8443` |
| 👤 **Usuario** | `admin` |
| 🔑 **Contraseña** | `SecretPassword` |

El certificado es autofirmado: en el navegador pulsa **Avanzado → Acceder**.

> [!TIP]
> La primera vez el panel tarda **3–5 minutos** en arrancar. Mientras tanto verás *"Wazuh dashboard server is not ready yet"*: es normal.

### ➕ Añadir equipos (agentes)

En el panel: **Agents management → Summary → Deploy new agent**. Elige el sistema operativo, pon la IP de este servidor y ejecuta en cada equipo los comandos que te muestra.
Los equipos necesitan llegar a este servidor por los puertos **1514/tcp** y **1515/tcp**.

> [!NOTE]
> La carpeta `wazuh-agent` del repo oficial ejecuta un agente **dentro de un contenedor**, que solo vigila ese contenedor. Para vigilar un servidor o un PC, instala el agente en ese equipo como se indica arriba.

---

## 🔑 Cambiar las contraseñas por defecto

> [!CAUTION]
> Las contraseñas por defecto están publicadas en GitHub. **Cámbialas en cuanto funcione**, sobre todo si el servidor es accesible desde la red.

| Usuario | Para qué sirve | Contraseña por defecto |
|---|---|---|
| `admin` | Entrar en el panel web | `SecretPassword` |
| `kibanaserver` | Conexión interna del panel con el indexer | `kibanaserver` |
| `wazuh-wui` | Conexión del panel con la API del manager | `MyS3cr37P450r.*-` |

Sigue la guía oficial de la versión instalada: **[Wazuh Docker → Changing the default password of Wazuh users](https://documentation.wazuh.com/current/deployment-options/docker/changing-default-password.html)**.
Los ficheros que se editan están en `wazuh-docker/single-node/` (`docker-compose.yml` y `config/wazuh_indexer/internal_users.yml`).

---

## 🧰 Uso diario

Siempre desde `wazuh-docker-deploy/wazuh-docker/single-node`:

| Acción | Comando |
|---|---|
| ▶️ Arrancar | `docker compose up -d` |
| ⏹️ Parar (conserva los datos) | `docker compose down` |
| 📋 Estado | `docker compose ps` |
| 🔁 Reiniciar el panel | `docker compose restart wazuh.dashboard` |
| 📜 Ver logs | `docker compose logs --tail 50 wazuh.dashboard` |
| 🗑️ **Desinstalar y borrar todo** | `docker compose down -v` |

> [!CAUTION]
> `docker compose down -v` borra **todos los datos** (alertas, agentes registrados, configuración). No lo uses para parar.

---

## 🩺 Solución de problemas

| ❌ Lo que ves | 🔍 Causa | ✅ Solución |
|---|---|---|
| `generate-indexer-certs.yml: no such file or directory` | Se ha clonado la rama `main` (5.x, desarrollo) | Borra `wazuh-docker/` y vuelve a ejecutar `./install.sh` |
| *"Wazuh dashboard server is not ready yet"* durante más de 5 min | El panel arrancó antes que el indexer | `docker compose restart wazuh.dashboard` y espera 1 min |
| `{"statusCode":500,"error":"Internal Server Error"}` al iniciar sesión | Cookie de sesión antigua en el navegador | Abre una ventana de **incógnito** o borra las cookies del sitio |
| `max virtual memory areas vm.max_map_count [65530] is too low` | Falta el ajuste del kernel | Vuelve a ejecutar `./install.sh` |
| `port is already allocated` | Otro servicio usa ese puerto | `DASHBOARD_PORT=9443 ./install.sh` (si es el del panel) |
| Un contenedor sale `Exited (137)` | Falta de memoria | `free -h` → más RAM o menos servicios en el servidor |
| `permission denied while trying to connect to the docker API` | Tu usuario no está en el grupo `docker` | Ver [Requisitos](#-requisitos) |

<details>
<summary>🔬 <b>Comprobaciones manuales</b></summary>

```bash
cd wazuh-docker/single-node

# ¿Responde el indexer?  → JSON con "cluster_name"
curl -k -u admin:SecretPassword https://localhost:9200

# ¿Responde la API del manager?  → JSON con "token"
curl -k -u wazuh-wui:'MyS3cr37P450r.*-' -X POST https://localhost:55000/security/user/authenticate

# ¿El panel ha arrancado?  → "Server running at https://0.0.0.0:5601"
docker compose logs --tail 20 wazuh.dashboard
```
</details>

---

## 📁 Contenido del repositorio

```
wazuh-docker-deploy/
├── install.sh     # Despliegue automático
├── .gitignore     # Excluye ./wazuh-docker (lo descarga install.sh)
└── README.md
```

Tras ejecutar `install.sh` aparece `wazuh-docker/`, una copia del repositorio oficial en la versión estable.

---

## 📚 Referencias

- 📦 Repositorio oficial: <https://github.com/wazuh/wazuh-docker>
- 🏷️ Versiones: <https://github.com/wazuh/wazuh-docker/releases>
- 📖 Documentación: <https://documentation.wazuh.com/current/deployment-options/docker/index.html>

<div align="center">

---

*Proyecto no oficial, no afiliado a Wazuh Inc. Wazuh es marca de Wazuh Inc.*

</div>
