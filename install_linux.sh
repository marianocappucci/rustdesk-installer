#!/usr/bin/env bash
# ============================================================
# Instalador de RustDesk para Linux - Compulibra
# ============================================================
# Instala (o actualiza) RustDesk desde el release oficial de GitHub y lo
# deja apuntando al servidor de Compulibra.
#
# Uso:
#   curl -fsSL https://raw.githubusercontent.com/marianocappucci/rustdesk-installer/main/install_linux.sh | sudo bash
#
# Opciones (con el script descargado: sudo bash install_linux.sh [opcion]):
#   --solo-config   no instala ni actualiza; sólo configura el servidor
#   --forzar        reinstala aunque ya esté la última versión
#
# Soporta Ubuntu/Debian (.deb), Fedora/RHEL (.rpm), openSUSE (.rpm) y
# Arch (.pkg.tar.zst), en x86_64 y aarch64.
#
# Todo el script vive dentro de main(): con `curl | bash` bash lee el
# script por la entrada estándar, y un comando que lea de ella (apt, por
# ejemplo) se comería el resto. Así se parsea entero antes de correr.

set -euo pipefail

# ── Servidor de Compulibra ───────────────────────────────────
ID_SERVER="149.50.136.218"
RELAY_SERVER="149.50.136.218"
API_SERVER=""
SERVER_KEY="e0wsBkM2RcYOdy2mDeI82FogAgkhTQePyKXZlyGPr8g="

RELEASE_API="https://api.github.com/repos/rustdesk/rustdesk/releases/latest"

info()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()    { printf '\033[1;32m ✓\033[0m %s\n' "$*"; }
aviso() { printf '\033[1;33m !\033[0m %s\n' "$*"; }
falla() { printf '\033[1;31m ✗ %s\033[0m\n' "$*" >&2; exit 1; }

# Cadena de --config de RustDesk: JSON en base64 URL-safe sin relleno, al
# revés (src/custom_server.rs, get_custom_server_from_config_string).
cadena_config() {
    printf '{"host":"%s","relay":"%s","api":"%s","key":"%s"}' \
        "$ID_SERVER" "$RELAY_SERVER" "$API_SERVER" "$SERVER_KEY" \
        | base64 | tr -d '\n=' | tr '+/' '-_' | rev
}

detectar_arquitectura() {
    case "$(uname -m)" in
        x86_64|amd64)  echo "x86_64" ;;
        aarch64|arm64) echo "aarch64" ;;
        *) falla "Arquitectura no soportada: $(uname -m) (sólo x86_64 y aarch64)." ;;
    esac
}

# Imprime el tipo de paquete: deb, rpm, suse o arch.
detectar_paquete() {
    if command -v apt-get >/dev/null 2>&1; then echo "deb"
    elif command -v zypper >/dev/null 2>&1; then echo "suse"
    elif command -v dnf >/dev/null 2>&1 || command -v yum >/dev/null 2>&1; then echo "rpm"
    elif command -v pacman >/dev/null 2>&1; then echo "arch"
    else falla "No reconozco el gestor de paquetes (apt, dnf, zypper o pacman)."
    fi
}

patron_asset() {
    local tipo="$1" arch="$2"
    case "$tipo" in
        deb)  echo "/rustdesk-[0-9.]+-${arch}\\.deb\$" ;;
        rpm)  echo "/rustdesk-[0-9.]+-[0-9]+\\.${arch}\\.rpm\$" ;;
        suse) echo "/rustdesk-[0-9.]+-[0-9]+\\.${arch}-suse\\.rpm\$" ;;
        arch)
            [ "$arch" = "x86_64" ] || falla "En Arch sólo hay paquete oficial para x86_64."
            echo "/rustdesk-[0-9.]+-[0-9]+-${arch}\\.pkg\\.tar\\.zst\$" ;;
    esac
}

version_instalada() {
    if command -v rustdesk >/dev/null 2>&1; then
        rustdesk --version 2>/dev/null | head -n1 | tr -d '[:space:]' || true
    fi
}

instalar_paquete() {
    local tipo="$1" archivo="$2"
    case "$tipo" in
        deb)
            apt-get update -qq </dev/null || aviso "apt-get update falló; sigo igual."
            DEBIAN_FRONTEND=noninteractive apt-get install -y "$archivo" </dev/null ;;
        rpm)
            if command -v dnf >/dev/null 2>&1; then dnf install -y "$archivo" </dev/null
            else yum install -y "$archivo" </dev/null
            fi ;;
        suse)
            zypper --non-interactive install --allow-unsigned-rpm "$archivo" </dev/null ;;
        arch)
            pacman -U --noconfirm "$archivo" </dev/null ;;
    esac
}

esperar_servicio() {
    local _
    for _ in $(seq 1 15); do
        if systemctl is-active --quiet rustdesk; then return 0; fi
        sleep 1
    done
    return 1
}

configurar() {
    info "Configurando el servidor ${ID_SERVER}..."
    systemctl enable --now rustdesk >/dev/null 2>&1 || true
    esperar_servicio || aviso "El servicio rustdesk no arrancó todavía; la config se guarda igual."
    sleep 2

    rustdesk --config "$(cadena_config)" </dev/null || true
    sleep 1

    local actual clave
    actual="$(rustdesk --option custom-rendezvous-server 2>/dev/null </dev/null | tr -d '[:space:]' || true)"
    clave="$(rustdesk --option key 2>/dev/null </dev/null | tr -d '[:space:]' || true)"
    if [ "$actual" != "$ID_SERVER" ] || [ "$clave" != "$SERVER_KEY" ]; then
        aviso "--config no quedó aplicado; pruebo opción por opción."
        rustdesk --option custom-rendezvous-server "$ID_SERVER" </dev/null || true
        rustdesk --option relay-server "$RELAY_SERVER" </dev/null || true
        rustdesk --option key "$SERVER_KEY" </dev/null || true
        actual="$(rustdesk --option custom-rendezvous-server 2>/dev/null </dev/null | tr -d '[:space:]' || true)"
        clave="$(rustdesk --option key 2>/dev/null </dev/null | tr -d '[:space:]' || true)"
    fi
    [ "$actual" = "$ID_SERVER" ] && [ "$clave" = "$SERVER_KEY" ] \
        || falla "No pude dejar configurado el servidor (leído: '${actual}')."
    ok "Servidor de IDs y relay: ${ID_SERVER}"

    systemctl restart rustdesk >/dev/null 2>&1 || true
    esperar_servicio || true
}

avisar_wayland() {
    local s
    command -v loginctl >/dev/null 2>&1 || return 0
    for s in $(loginctl list-sessions --no-legend 2>/dev/null | awk '{print $1}'); do
        if [ "$(loginctl show-session "$s" -p Type --value 2>/dev/null)" = "wayland" ]; then
            aviso "Hay una sesión gráfica con Wayland. Para que te puedan controlar sin que"
            aviso "aceptes cada vez, conviene entrar con «Ubuntu en Xorg» (engranaje del login)."
            return 0
        fi
    done
}

main() {
    local solo_config=0 forzar=0 arg
    for arg in "$@"; do
        case "$arg" in
            --solo-config) solo_config=1 ;;
            --forzar)      forzar=1 ;;
            -h|--help) sed -n '2,20p' "$0" 2>/dev/null || true; exit 0 ;;
            *) falla "Opción desconocida: $arg" ;;
        esac
    done

    [ "$(id -u)" -eq 0 ] || falla "Hace falta correrlo con sudo:  curl -fsSL <url> | sudo bash"
    command -v systemctl >/dev/null 2>&1 || falla "Este instalador necesita systemd."
    command -v curl >/dev/null 2>&1 || falla "Falta curl."

    echo
    echo "  Instalador de RustDesk - Compulibra"
    echo "  Instalalo sólo si un técnico de Compulibra te lo pidió."
    echo

    if [ "$solo_config" -eq 0 ]; then
        local arch tipo release ultima instalada url tmp
        arch="$(detectar_arquitectura)"
        tipo="$(detectar_paquete)"
        info "Consultando la última versión de RustDesk..."
        release="$(curl -fsSL "$RELEASE_API")" || falla "No pude consultar GitHub."
        ultima="$(printf '%s' "$release" | grep -o '"tag_name": *"[^"]*"' | head -n1 | cut -d'"' -f4)"
        instalada="$(version_instalada)"

        if [ -n "$instalada" ] && [ "$instalada" = "$ultima" ] && [ "$forzar" -eq 0 ]; then
            ok "RustDesk ${instalada} ya está instalado y al día."
        else
            if [ -n "$instalada" ]; then info "Actualizando RustDesk ${instalada} → ${ultima}"
            else info "Instalando RustDesk ${ultima} (${tipo}, ${arch})"
            fi
            url="$(printf '%s' "$release" | grep -o '"browser_download_url": *"[^"]*"' \
                   | cut -d'"' -f4 | grep -E "$(patron_asset "$tipo" "$arch")" | head -n1 || true)"
            [ -n "$url" ] || falla "No encontré el paquete ${tipo}/${arch} en el release ${ultima}."

            tmp="$(mktemp -d)"
            # shellcheck disable=SC2064  # se expande ahora a propósito
            trap "rm -rf '$tmp'" EXIT
            local archivo="${tmp}/${url##*/}"
            info "Descargando ${url##*/}..."
            curl -fL --progress-bar -o "$archivo" "$url" || falla "Falló la descarga."
            chmod 644 "$archivo"; chmod 755 "$tmp"   # apt baja privilegios para leerlo
            instalar_paquete "$tipo" "$archivo" || falla "Falló la instalación del paquete."
            ok "RustDesk $(version_instalada) instalado."
        fi
    fi

    command -v rustdesk >/dev/null 2>&1 || falla "RustDesk no está instalado (sacá --solo-config)."
    configurar

    local rid
    rid="$(rustdesk --get-id 2>/dev/null </dev/null | tr -d '[:space:]' || true)"
    echo
    if [ -n "$rid" ]; then
        printf '  \033[1mTu ID de RustDesk: %s\033[0m\n' "$rid"
        echo "  Pasáselo al técnico de Compulibra."
    else
        echo "  Abrí RustDesk para ver tu ID y pasáselo al técnico de Compulibra."
    fi
    echo
    avisar_wayland
}

main "$@"
