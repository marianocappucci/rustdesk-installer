#!/bin/bash
# ============================================================
# Instalador de RustDesk para macOS - Compulibra
# ============================================================
# Instala (o actualiza) RustDesk desde el release oficial de GitHub y lo
# deja apuntando al servidor de Compulibra.
#
# Uso (en la Terminal; pide la contraseña del Mac):
#   curl -fsSL https://raw.githubusercontent.com/marianocappucci/rustdesk-installer/main/install_mac.sh | sudo bash
#
# Opciones (con el script descargado: sudo bash install_mac.sh [opcion]):
#   --solo-config   no instala ni actualiza; sólo configura el servidor
#   --forzar        reinstala aunque ya esté la última versión
#
# Apple Silicon (arm64) e Intel (x86_64). Compatible con el bash 3.2 que
# trae macOS. Todo vive dentro de main() para que `curl | bash` parsee el
# script entero antes de ejecutar nada.
#
# Lo que no se puede automatizar: macOS no deja que un script otorgue los
# permisos de Grabación de pantalla y Accesibilidad. El script abre esos
# paneles y explica qué tildar.

set -euo pipefail

# ── Servidor de Compulibra ───────────────────────────────────
ID_SERVER="149.50.136.218"
RELAY_SERVER="149.50.136.218"
API_SERVER=""
SERVER_KEY="e0wsBkM2RcYOdy2mDeI82FogAgkhTQePyKXZlyGPr8g="

RELEASE_API="https://api.github.com/repos/rustdesk/rustdesk/releases/latest"
APP="/Applications/RustDesk.app"
BIN="${APP}/Contents/MacOS/RustDesk"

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

version_instalada() {
    if [ -d "$APP" ]; then
        defaults read "${APP}/Contents/Info" CFBundleShortVersionString 2>/dev/null || true
    fi
}

cerrar_rustdesk() {
    local _
    pkill -x RustDesk 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        pgrep -x RustDesk >/dev/null 2>&1 || return 0
        sleep 1
    done
    pkill -9 -x RustDesk 2>/dev/null || true
}

# Escribe las opciones del servidor en un RustDesk2.toml, conservando lo
# demás que tenga. Las claves propias se sacan de [options] y se vuelven a
# poner; api-server sólo si no está vacío.
escribir_toml() {
    local archivo="$1" tmp
    tmp="$(mktemp)"
    [ -f "$archivo" ] || : > "$archivo"
    awk -v id="$ID_SERVER" -v relay="$RELAY_SERVER" -v key="$SERVER_KEY" -v api="$API_SERVER" '
        function propias() {
            printf "custom-rendezvous-server = '\''%s'\''\n", id
            printf "relay-server = '\''%s'\''\n", relay
            printf "key = '\''%s'\''\n", key
            if (api != "") printf "api-server = '\''%s'\''\n", api
        }
        /^\[options\][[:space:]]*$/ { print; propias(); en_opciones = 1; hecho = 1; next }
        /^\[/ { en_opciones = 0 }
        en_opciones && $1 ~ /^(custom-rendezvous-server|relay-server|key|api-server)$/ { next }
        { print }
        END { if (!hecho) { print ""; print "[options]"; propias() } }
    ' "$archivo" > "$tmp"
    cat "$tmp" > "$archivo"
    rm -f "$tmp"
}

instalar() {
    local forzar="$1" arch release ultima instalada url tmp mnt
    case "$(uname -m)" in
        arm64)  arch="aarch64" ;;
        x86_64) arch="x86_64" ;;
        *) falla "Arquitectura no soportada: $(uname -m)." ;;
    esac

    info "Consultando la última versión de RustDesk..."
    release="$(curl -fsSL "$RELEASE_API")" || falla "No pude consultar GitHub."
    ultima="$(printf '%s' "$release" | grep -o '"tag_name": *"[^"]*"' | head -n1 | cut -d'"' -f4)"
    instalada="$(version_instalada)"

    if [ -n "$instalada" ] && [ "$instalada" = "$ultima" ] && [ "$forzar" -eq 0 ]; then
        ok "RustDesk ${instalada} ya está instalado y al día."
        return 0
    fi
    if [ -n "$instalada" ]; then info "Actualizando RustDesk ${instalada} → ${ultima}"
    else info "Instalando RustDesk ${ultima} (${arch})"
    fi

    url="$(printf '%s' "$release" | grep -o '"browser_download_url": *"[^"]*"' \
           | cut -d'"' -f4 | grep -E "/rustdesk-[0-9.]+-${arch}\\.dmg\$" | head -n1 || true)"
    [ -n "$url" ] || falla "No encontré el .dmg para ${arch} en el release ${ultima}."

    tmp="$(mktemp -d)"
    mnt="${tmp}/volumen"
    # shellcheck disable=SC2064  # se expande ahora a propósito
    trap "hdiutil detach -quiet '$mnt' 2>/dev/null || true; rm -rf '$tmp'" EXIT

    info "Descargando ${url##*/}..."
    curl -fL --progress-bar -o "${tmp}/rustdesk.dmg" "$url" || falla "Falló la descarga."

    mkdir -p "$mnt"
    hdiutil attach -nobrowse -quiet -mountpoint "$mnt" "${tmp}/rustdesk.dmg" </dev/null \
        || falla "No pude abrir el .dmg."
    [ -d "${mnt}/RustDesk.app" ] || falla "El .dmg no trae RustDesk.app."

    cerrar_rustdesk
    rm -rf "$APP"
    ditto "${mnt}/RustDesk.app" "$APP" || falla "No pude copiar RustDesk a Aplicaciones."
    hdiutil detach -quiet "$mnt" || true
    xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
    ok "RustDesk $(version_instalada) instalado en Aplicaciones."
}

main() {
    local solo_config=0 forzar=0 arg usuario casa prefs rid
    for arg in "$@"; do
        case "$arg" in
            --solo-config) solo_config=1 ;;
            --forzar)      forzar=1 ;;
            -h|--help) sed -n '2,22p' "$0" 2>/dev/null || true; exit 0 ;;
            *) falla "Opción desconocida: $arg" ;;
        esac
    done

    [ "$(uname -s)" = "Darwin" ] || falla "Este instalador es para macOS."
    [ "$(id -u)" -eq 0 ] || falla "Hace falta correrlo con sudo:  curl -fsSL <url> | sudo bash"

    # El usuario que está frente a la pantalla (sudo deja root como $USER).
    usuario="$(stat -f%Su /dev/console)"
    if [ -z "$usuario" ] || [ "$usuario" = "root" ] || [ "$usuario" = "loginwindow" ]; then
        falla "No hay ningún usuario con la sesión abierta en el Mac."
    fi
    casa="$(dscl . -read "/Users/${usuario}" NFSHomeDirectory 2>/dev/null | awk '{print $2}')"
    [ -d "$casa" ] || falla "No encuentro la carpeta de ${usuario}."

    echo
    echo "  Instalador de RustDesk - Compulibra"
    echo "  Instalalo sólo si un técnico de Compulibra te lo pidió."
    echo

    [ "$solo_config" -eq 1 ] || instalar "$forzar"
    [ -x "$BIN" ] || falla "RustDesk no está en Aplicaciones (sacá --solo-config)."

    info "Configurando el servidor ${ID_SERVER}..."
    cerrar_rustdesk

    # 1) La config del usuario, que es la que lee la app.
    prefs="${casa}/Library/Preferences/com.carriez.RustDesk"
    sudo -u "$usuario" mkdir -p "$prefs"
    escribir_toml "${prefs}/RustDesk2.toml"
    chown "$usuario" "${prefs}/RustDesk2.toml"

    # 2) La del servicio (root), por la vía oficial.
    "$BIN" --config "$(cadena_config)" </dev/null >/dev/null 2>&1 || true

    grep -q "^custom-rendezvous-server = '${ID_SERVER}'" "${prefs}/RustDesk2.toml" \
        || falla "No pude dejar configurado el servidor en ${prefs}."
    ok "Servidor de IDs y relay: ${ID_SERVER}"

    info "Abriendo RustDesk..."
    sudo -u "$usuario" open -a "$APP" || true

    # El ID lo genera la app al arrancar, en RustDesk.toml del usuario.
    rid=""
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
        rid="$(grep -E "^id = " "${prefs}/RustDesk.toml" 2>/dev/null | head -n1 | cut -d"'" -f2 || true)"
        [ -n "$rid" ] && break
        sleep 1
    done

    echo
    if [ -n "$rid" ]; then
        printf '  \033[1mTu ID de RustDesk: %s\033[0m\n' "$rid"
        echo "  Pasáselo al técnico de Compulibra."
    else
        echo "  Mirá tu ID en la ventana de RustDesk y pasáselo al técnico de Compulibra."
    fi

    echo
    aviso "Falta un paso que macOS sólo deja hacer a mano:"
    echo "    Ajustes del Sistema → Privacidad y seguridad:"
    echo "      • Grabación de pantalla (y audio del sistema) → activar RustDesk"
    echo "      • Accesibilidad → activar RustDesk"
    echo "    Si RustDesk ofrece instalar o habilitar su servicio, aceptalo: es lo"
    echo "    que permite conectarse sin que tengas que estar frente al Mac."
    echo
    sudo -u "$usuario" open "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture" 2>/dev/null || true
    sleep 1
    sudo -u "$usuario" open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility" 2>/dev/null || true
}

main "$@"
