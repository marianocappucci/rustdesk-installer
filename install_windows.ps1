# ============================================================
# Instalador de RustDesk para Windows, todo por consola - Compulibra
# ============================================================
# Uso (en PowerShell, no hace falta abrirlo como administrador):
#   irm https://compulibra.com.ar/soporte/windows.ps1 | iex
#
# Sin ventanas: si la consola no es de administrador, pide el permiso de
# Windows (UAC) y corre la instalación elevada en segundo plano, mientras
# esta misma consola muestra el avance. Al final muestra el ID.
#
# Si RustDesk ya está instalado, no toca la versión: sólo configura el
# servidor. Corre en Windows PowerShell 5.1 y en PowerShell 7.
#
# Ojo: se ejecuta con `iex`, así que nada de `exit` (cerraría la consola
# del usuario); se sale con `return`.

$CB_URL_ESTE     = 'https://compulibra.com.ar/soporte/windows.ps1'
$CB_ID_SERVER    = '149.50.136.218'
$CB_RELAY_SERVER = '149.50.136.218'
$CB_API_SERVER   = ''
$CB_SERVER_KEY   = 'e0wsBkM2RcYOdy2mDeI82FogAgkhTQePyKXZlyGPr8g='
$CB_RELEASE_API  = 'https://api.github.com/repos/rustdesk/rustdesk/releases/latest'
$CB_USER_AGENT   = 'Compulibra-RustDesk-Installer/3.0'

# PowerShell 5.1 en equipos viejos puede no ofrecer TLS 1.2 por defecto.
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

# ── Salida ───────────────────────────────────────────────────
# La parte elevada escribe a un log que la consola del usuario va
# mostrando; cada línea es TIPO|texto. Sin log, se escribe directo.
function CB-Mostrar([string]$tipo, [string]$texto) {
    switch ($tipo) {
        'PASO'  { Write-Host "==> $texto" -ForegroundColor Cyan }
        'OK'    { Write-Host " +  $texto" -ForegroundColor Green }
        'AVISO' { Write-Host " !  $texto" -ForegroundColor Yellow }
        'ERROR' { Write-Host " x  $texto" -ForegroundColor Red }
        default { Write-Host "    $texto" }
    }
}

function CB-MostrarId([string]$id) {
    Write-Host ''
    Write-Host '  ========================================' -ForegroundColor Green
    Write-Host "     Tu ID de RustDesk:  $id" -ForegroundColor Green
    Write-Host '  ========================================' -ForegroundColor Green
    Write-Host '  Pasale ese número al técnico de Compulibra.'
}

function CB-Linea([string]$tipo, [string]$texto) {
    if ($script:CB_LOG) {
        for ($i = 0; $i -lt 20; $i++) {
            try { [IO.File]::AppendAllText($script:CB_LOG, "$tipo|$texto`r`n", (New-Object Text.UTF8Encoding $false)); return }
            catch { Start-Sleep -Milliseconds 100 }
        }
    } elseif ($tipo -eq 'ID') {
        CB-MostrarId $texto
    } elseif ($tipo -notin @('FIN', 'EXE')) {
        CB-Mostrar $tipo $texto
    }
}

# Cadena de --config de RustDesk: JSON en base64 URL-safe sin relleno, al
# revés (src/custom_server.rs, get_custom_server_from_config_string).
function CB-CadenaConfig {
    $json = '{"host":"' + $CB_ID_SERVER + '","relay":"' + $CB_RELAY_SERVER + '","api":"' + $CB_API_SERVER + '","key":"' + $CB_SERVER_KEY + '"}'
    $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json)).TrimEnd('=').Replace('+', '-').Replace('/', '_')
    $arr = $b64.ToCharArray(); [Array]::Reverse($arr)
    return -join $arr
}

# Deja en la sección [options] de RustDesk2.toml el servidor, el relay y la
# clave, sin pisar el resto de las opciones del archivo.
function CB-EscribirOpciones([string]$dir) {
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory $dir -Force | Out-Null }
    $archivo = Join-Path $dir 'RustDesk2.toml'
    $claves  = @('custom-rendezvous-server', 'relay-server', 'key')
    $valores = @($CB_ID_SERVER, $CB_RELAY_SERVER, $CB_SERVER_KEY)
    $lineas = New-Object System.Collections.Generic.List[string]
    if (Test-Path $archivo) { foreach ($l in [IO.File]::ReadAllLines($archivo)) { $lineas.Add($l) } }

    $ini = -1
    for ($i = 0; $i -lt $lineas.Count; $i++) { if ($lineas[$i].Trim() -eq '[options]') { $ini = $i; break } }
    if ($ini -lt 0) {
        if ($lineas.Count -gt 0 -and $lineas[$lineas.Count - 1].Trim() -ne '') { $lineas.Add('') }
        $lineas.Add('[options]'); $ini = $lineas.Count - 1
    }
    $fin = $lineas.Count
    for ($i = $ini + 1; $i -lt $lineas.Count; $i++) { if ($lineas[$i].Trim().StartsWith('[')) { $fin = $i; break } }

    # Saca las claves viejas de la sección y pone las nuevas al principio.
    for ($i = $fin - 1; $i -gt $ini; $i--) {
        foreach ($k in $claves) {
            if ($lineas[$i] -match ('^\s*' + [regex]::Escape($k) + '\s*=')) { $lineas.RemoveAt($i); break }
        }
    }
    for ($j = 0; $j -lt $claves.Count; $j++) { $lineas.Insert($ini + 1 + $j, "$($claves[$j]) = '$($valores[$j])'") }
    [IO.File]::WriteAllText($archivo, (($lineas -join "`r`n") + "`r`n"), (New-Object Text.UTF8Encoding $false))
}

function CB-BuscarExe {
    @("$env:ProgramFiles\RustDesk\rustdesk.exe", "${env:ProgramFiles(x86)}\RustDesk\rustdesk.exe") |
        Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
}

function CB-VersionInstalada {
    foreach ($k in @('HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
                     'HKLM:\Software\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*')) {
        $p = Get-ItemProperty $k -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like '*RustDesk*' } | Select-Object -First 1
        if ($p) { return [string]$p.DisplayVersion }
    }
    return $null
}

function CB-LeerId([string]$exe, [string[]]$dirs) {
    try {
        $tmp = Join-Path $env:TEMP ('rdid_' + [guid]::NewGuid().ToString('N') + '.txt')
        $p = Start-Process $exe -ArgumentList '--get-id' -WindowStyle Hidden -PassThru -RedirectStandardOutput $tmp -ErrorAction Stop
        if (-not $p.WaitForExit(15000)) { try { $p.Kill() } catch {} }
        if (Test-Path $tmp) {
            $out = ([IO.File]::ReadAllText($tmp)).Trim()
            Remove-Item $tmp -Force -ErrorAction SilentlyContinue
            if ($out -match '^\d{6,12}$') { return $out }
        }
    } catch {}
    foreach ($d in $dirs) {
        $f = Join-Path $d 'RustDesk.toml'
        if (-not (Test-Path $f)) { continue }
        try {
            $m = [regex]::Match([IO.File]::ReadAllText($f), "(?m)^\s*id\s*=\s*['""]?(\d{6,12})")
            if ($m.Success) { return $m.Groups[1].Value }
        } catch {}
    }
    return $null
}

# ── Instalación (ya con permisos de administrador) ───────────
function CB-Instalar([string]$appDataUsuario) {
    $exe = CB-BuscarExe
    $version = CB-VersionInstalada

    if ($exe -or $version) {
        $cual = ''; if ($version) { $cual = " (versión $version)" }
        CB-Linea 'OK' "RustDesk ya está instalado$cual`: sólo se configura el servidor."
    } else {
        CB-Linea 'PASO' 'Buscando la última versión de RustDesk...'
        $rel = Invoke-RestMethod -Uri $CB_RELEASE_API -UseBasicParsing -TimeoutSec 30 -UserAgent $CB_USER_AGENT `
            -Headers @{ 'Accept' = 'application/vnd.github.v3+json' }
        $asset = $rel.assets | Where-Object { $_.name -match 'x86_64.*\.msi$' } | Select-Object -First 1
        if (-not $asset) { throw 'No encontré el instalador MSI en el último release de RustDesk.' }
        $version = $rel.tag_name
        $mb = [Math]::Round($asset.size / 1MB, 1)
        CB-Linea 'OK' "Última versión: $version"

        CB-Linea 'PASO' "Descargando RustDesk ($mb MB) desde su sitio oficial..."
        $dir = Join-Path $env:TEMP ('rd_setup_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory $dir -Force | Out-Null
        $msi = Join-Path $dir 'rustdesk.msi'
        $prev = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
        try {
            Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $msi -UseBasicParsing -TimeoutSec 900 -UserAgent $CB_USER_AGENT
        } finally { $ProgressPreference = $prev }
        if ((Get-Item $msi).Length -lt 5MB) { throw 'La descarga quedó incompleta; volvé a correr la línea.' }
        CB-Linea 'OK' 'Descarga completa.'

        CB-Linea 'PASO' 'Instalando (puede tardar uno o dos minutos)...'
        Get-Process rustdesk -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        $msiLog = Join-Path $dir 'msi.log'
        $p = Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /quiet /norestart /l*v `"$msiLog`"" -Wait -PassThru
        if ($p.ExitCode -notin @(0, 1641, 3010)) { throw "El instalador de RustDesk falló (código $($p.ExitCode))." }
        Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue
        CB-Linea 'OK' "RustDesk $version instalado."

        for ($i = 0; $i -lt 30 -and -not $exe; $i++) { Start-Sleep -Seconds 1; $exe = CB-BuscarExe }
        if (-not $exe) { throw 'No encuentro rustdesk.exe después de instalar.' }
    }

    CB-Linea 'PASO' 'Configurando el servidor de Compulibra...'
    # El MSI deja RustDesk abierto; se cierra para escribir la config.
    Start-Sleep -Seconds 2
    Get-Process rustdesk -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    # Con el servicio andando, RustDesk pisa RustDesk2.toml apenas lo ve cambiar.
    $svc = Get-Service -Name 'RustDesk' -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -eq 'Running') { Stop-Service -Name 'RustDesk' -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Seconds 1

    # El servicio corre como LocalService y lee la config de su propio perfil.
    $dirs = @("$env:SystemRoot\ServiceProfiles\LocalService\AppData\Roaming\RustDesk\config")
    if ($appDataUsuario) { $dirs += (Join-Path $appDataUsuario 'RustDesk\config') }
    $dirAdmin = Join-Path $env:APPDATA 'RustDesk\config'
    if ($dirs -notcontains $dirAdmin) { $dirs += $dirAdmin }
    foreach ($d in $dirs) {
        try { CB-EscribirOpciones $d } catch { CB-Linea 'AVISO' "No pude escribir la config en $d ($($_.Exception.Message))." }
    }

    if ($svc) {
        try { Start-Service -Name 'RustDesk' -ErrorAction Stop } catch { CB-Linea 'AVISO' 'El servicio de RustDesk no arrancó todavía; la config queda guardada.' }
    }
    # Refuerzo: la misma config por la línea de comandos de RustDesk.
    try {
        $p = Start-Process $exe -ArgumentList '--config', (CB-CadenaConfig) -WindowStyle Hidden -PassThru -ErrorAction Stop
        if (-not $p.WaitForExit(20000)) { try { $p.Kill() } catch {} }
    } catch {}
    CB-Linea 'OK' "Servidor $CB_ID_SERVER configurado."

    CB-Linea 'PASO' 'Obteniendo tu ID...'
    $id = $null
    for ($i = 0; $i -lt 6 -and -not $id; $i++) {
        $id = CB-LeerId $exe $dirs
        if (-not $id) { Start-Sleep -Seconds 3 }
    }
    if ($id) { CB-Linea 'ID' $id } else { CB-Linea 'AVISO' 'El ID aparece en la ventana de RustDesk en unos segundos.' }
    CB-Linea 'EXE' $exe
}

# ── Parte del usuario: pide permiso y muestra el avance ──────
function CB-Principal {
    Write-Host ''
    Write-Host 'Soporte remoto - Compulibra' -ForegroundColor Cyan
    Write-Host 'Instala RustDesk desde su sitio oficial y lo conecta al servidor de Compulibra.'
    Write-Host 'Seguí sólo si un técnico de Compulibra te lo pidió.' -ForegroundColor Yellow
    Write-Host ''

    $esAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)

    if ($esAdmin) {
        $script:CB_LOG = $null
        try {
            CB-Instalar $env:APPDATA
            Write-Host ''
            CB-Mostrar 'OK' 'Listo. Ya podés cerrar esta ventana.'
        } catch { CB-Mostrar 'ERROR' $_.Exception.Message }
        return
    }

    $log = Join-Path $env:TEMP ('compulibra-rustdesk-' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.log')
    [IO.File]::WriteAllText($log, '', (New-Object Text.UTF8Encoding $false))
    $q = { param($s) "'" + ($s -replace "'", "''") + "'" }
    $cmd = "`$env:CB_RD_LOG = $(& $q $log); `$env:CB_RD_APPDATA = $(& $q $env:APPDATA); irm $(& $q $CB_URL_ESTE) | iex"
    # Codificado, para que ni espacios ni comillas de las rutas se rompan.
    $cod = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))

    CB-Mostrar 'PASO' 'Windows va a pedir permiso para hacer cambios: aceptá con «Sí».'
    try {
        $proc = Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -PassThru -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $cod)
    } catch {
        CB-Mostrar 'AVISO' 'No se dio el permiso de administrador: no se instaló nada.'
        Remove-Item $log -Force -ErrorAction SilentlyContinue
        return
    }

    # Muestra el log a medida que crece, hasta que la parte elevada termina.
    $leido = 0; $id = $null; $exe = $null; $fin = $null; $resto = ''
    while ($true) {
        $termino = $proc.HasExited
        try {
            $fs = [IO.File]::Open($log, 'Open', 'Read', 'ReadWrite')
            try {
                if ($fs.Length -gt $leido) {
                    [void]$fs.Seek($leido, 'Begin')
                    $buf = New-Object byte[] ($fs.Length - $leido)
                    $n = $fs.Read($buf, 0, $buf.Length); $leido += $n
                    $resto += [Text.Encoding]::UTF8.GetString($buf, 0, $n)
                }
            } finally { $fs.Close() }
        } catch {}
        while ($resto.Contains("`n")) {
            $i = $resto.IndexOf("`n"); $linea = $resto.Substring(0, $i).TrimEnd("`r"); $resto = $resto.Substring($i + 1)
            $sep = $linea.IndexOf('|'); if ($sep -lt 0) { continue }
            $tipo = $linea.Substring(0, $sep); $texto = $linea.Substring($sep + 1)
            switch ($tipo) {
                'ID'    { $id = $texto }
                'EXE'   { $exe = $texto }
                'FIN'   { $fin = $texto }
                default { CB-Mostrar $tipo $texto }
            }
        }
        if ($termino) { break }
        Start-Sleep -Milliseconds 300
    }
    Remove-Item $log -Force -ErrorAction SilentlyContinue

    if ($fin -ne 'OK') {
        if (-not $fin) { CB-Mostrar 'ERROR' 'La instalación se cortó antes de terminar.' }
        Write-Host '    Volvé a correr la línea o avisale al técnico.'
        return
    }
    # Abre RustDesk como el usuario (no como administrador), minimizado.
    if ($exe -and (Test-Path $exe)) { Start-Process $exe -WindowStyle Minimized -ErrorAction SilentlyContinue }
    if ($id) { CB-MostrarId $id }
    Write-Host ''
    CB-Mostrar 'OK' 'Listo. Ya podés cerrar esta ventana.'
}

# ── Arranque ─────────────────────────────────────────────────
if ($env:CB_RD_LOG) {
    # Parte elevada, lanzada por CB-Principal: escribe al log y termina.
    $script:CB_LOG = $env:CB_RD_LOG
    try { CB-Instalar $env:CB_RD_APPDATA; CB-Linea 'FIN' 'OK' }
    catch { CB-Linea 'ERROR' $_.Exception.Message; CB-Linea 'FIN' 'ERROR' }
} else {
    CB-Principal
}
