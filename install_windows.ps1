# ============================================================
# Instalador de RustDesk para Windows por línea de comandos - Compulibra
# ============================================================
# Uso (en PowerShell, no hace falta abrirlo como administrador):
#   irm https://compulibra.com.ar/soporte/windows.ps1 | iex
#
# Es un arranque chico: si no corre como administrador, pide el permiso de
# Windows (UAC) y se vuelve a lanzar elevado; ya con permisos, baja y corre
# el instalador gráfico de siempre (install_gui.ps1, el mismo que se compila
# a instalar_rustdesk.exe). Así hay un solo instalador que mantener.

$URL_ESTE = 'https://compulibra.com.ar/soporte/windows.ps1'
$URL_GUI  = 'https://raw.githubusercontent.com/marianocappucci/rustdesk-installer/main/install_gui.ps1'

# PowerShell 5.1 en equipos viejos puede no ofrecer TLS 1.2 por defecto.
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$identidad = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $identidad.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'Instalador de RustDesk - Compulibra' -ForegroundColor Cyan
    Write-Host 'Windows va a pedir permiso para hacer cambios: aceptá con "Sí".'
    try {
        Start-Process powershell.exe -Verb RunAs -WindowStyle Minimized -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass',
            '-Command', "irm '$URL_ESTE' | iex"
        )
        Write-Host 'Listo: seguí en la ventana del instalador.' -ForegroundColor Green
    } catch {
        Write-Host 'No se otorgó el permiso de administrador; no se instaló nada.' -ForegroundColor Yellow
    }
    return
}

Write-Host 'Descargando el instalador de RustDesk...'
Invoke-Expression (Invoke-RestMethod -Uri $URL_GUI -UseBasicParsing)
