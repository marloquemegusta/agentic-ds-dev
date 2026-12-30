# Funciones comunes del buzon. Se carga con dot-source: . "$PSScriptRoot\comun.ps1"

# Carpeta real de la skill DS. buzon\ suele usarse por una junction (~\.claude\skills\buzon):
# hay que resolver el destino del enlace antes de subir un nivel.
function Get-SkillRoot {
    $d = $PSScriptRoot
    for ($n = 0; $n -lt 10; $n++) {
        $i = Get-Item -LiteralPath $d -Force -ErrorAction SilentlyContinue
        if (-not $i -or -not $i.LinkType) { break }
        $t = "$(@($i.Target)[0])" -replace '^\\\?\?\\', ''
        if (-not $t) { break }
        if (-not [IO.Path]::IsPathRooted($t)) { $t = [IO.Path]::GetFullPath((Join-Path (Split-Path $d -Parent) $t)) }
        $d = $t.TrimEnd('\')
    }
    Split-Path $d -Parent
}

# git escribe las rutas en UTF-8. Devuelve las lineas; el resultado queda en $LASTEXITCODE.
function Invoke-BuzonGit([string]$En, [string[]]$Orden) {
    $ErrorActionPreference = 'Continue'
    $antes = $null
    try { $antes = [Console]::OutputEncoding } catch {}
    # Sin consola (tarea programada) no deja cambiarla: PowerShell lee con la suya y se deshace aqui.
    $utf8 = $false
    try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false); $utf8 = $true } catch {}
    try {
        if ($utf8 -or -not $antes) { git -C $En -c core.quotepath=false @Orden 2>$null }
        else { git -C $En -c core.quotepath=false @Orden 2>$null | ForEach-Object { [Text.Encoding]::UTF8.GetString($antes.GetBytes("$_")) } }
    }
    finally { if ($antes) { try { [Console]::OutputEncoding = $antes } catch {} } }
}

function Read-BuzonJson([string]$Archivo) {
    try { [IO.File]::ReadAllText($Archivo, [Text.Encoding]::UTF8) | ConvertFrom-Json -ErrorAction Stop }
    catch { throw "$Archivo no es un JSON valido: $($_.Exception.Message)" }
}

# El proyecto DS de una ruta (sube hasta .ds-game-dev\project.json). $null si no hay.
# Raiz es la misma carpeta en la copia principal; Repo, la raiz git de la copia principal.
function Get-Buzon([string]$Proyecto, [switch]$SinGit) {
    if (-not $Proyecto) { $Proyecto = (Get-Location).ProviderPath }
    $i = Get-Item -LiteralPath $Proyecto -Force -ErrorAction SilentlyContinue
    if (-not $i) { return $null }
    $p = if ($i.PSIsContainer) { $i.FullName } else { $i.DirectoryName }
    while ($p -and -not (Test-Path -LiteralPath (Join-Path $p '.ds-game-dev\project.json'))) { $p = Split-Path $p -Parent }
    if (-not $p) { return $null }
    if ($p -notmatch '^[A-Za-z]:\\$') { $p = $p.TrimEnd('\') }

    $raiz = $p; $repo = $p; $git = $false
    if (-not $SinGit -and (Get-Command git -ErrorAction SilentlyContinue)) {
        $r = @(Invoke-BuzonGit $p @('rev-parse', '--path-format=absolute', '--git-common-dir', '--show-prefix'))
        if ($LASTEXITCODE -eq 0 -and $r.Count) {
            $git = $true
            $comun = $r[0] -replace '/', '\'
            $sub = if ($r.Count -gt 1) { ($r[1] -replace '/', '\').TrimEnd('\') } else { '' }
            if ((Split-Path $comun -Leaf) -eq '.git') { $repo = Split-Path $comun -Parent }
            else { $repo = "$(Invoke-BuzonGit $p @('rev-parse', '--show-toplevel'))" -replace '/', '\' }
            $raiz = if ($sub) { Join-Path $repo $sub } else { $repo }
        }
    }

    $cfg = Read-BuzonJson (Join-Path $p '.ds-game-dev\project.json')
    $inbox = $cfg.inbox
    $principal = Join-Path $raiz '.ds-game-dev\project.json'
    if (-not $inbox.board -and $raiz -ne $p -and (Test-Path -LiteralPath $principal)) {
        $otro = (Read-BuzonJson $principal).inbox
        if ($otro.board -or -not $inbox) { $inbox = $otro }
    }

    $base = "$($inbox.mainBranch)"
    if (-not $base -and $git) { $base = "$(Invoke-BuzonGit $repo @('symbolic-ref', '--short', '-q', 'HEAD'))" }
    [pscustomobject]@{
        Carpeta = $p; Raiz = $raiz; Repo = $repo
        Titulo  = if ($cfg.title) { "$($cfg.title)" } else { Split-Path $raiz -Leaf }
        Board   = "$($inbox.board)"; Url = "$($inbox.url)"; Base = $base
        Blocked = @($inbox.blocked | Where-Object { $_ }); Git = $git
    }
}

# Registro de proyectos de esta maquina: una carpeta (copia principal) por linea.
function Get-RegistroRuta {
    $r = if ($env:BUZON_REGISTRO) { $env:BUZON_REGISTRO } else { Join-Path $HOME '.claude\buzon-proyectos.txt' }
    $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($r)
}
function Get-Registro {
    $f = Get-RegistroRuta
    if (Test-Path -LiteralPath $f) { [IO.File]::ReadAllLines($f, [Text.Encoding]::UTF8) | ForEach-Object { $_.Trim() } | Where-Object { $_ } }
}
function Add-Registro([string]$Raiz) {
    $f = Get-RegistroRuta
    $l = @(Get-Registro)
    if (@($l | Where-Object { $_.TrimEnd('\') -eq $Raiz.TrimEnd('\') }).Count) { return }
    New-Item -ItemType Directory -Force -Path (Split-Path $f -Parent) | Out-Null
    [IO.File]::WriteAllLines($f, [string[]]($l + $Raiz), (New-Object Text.UTF8Encoding($false)))
}
