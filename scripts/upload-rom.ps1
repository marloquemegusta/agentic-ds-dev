[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string]$ProjectPath,
    # Defaults to the project's "rom" from .ds-game-dev/project.json.
    [string]$RomPath,
    [switch]$ConfirmUpload,
    # Tope de la subida en segundos (por defecto 1200 = 20 min; ROMs pesadas o redes lentas).
    [int]$MaxTimeSeconds = 1200,
    # Salta la prueba de arranque (project.json "bootCheck"); solo si el usuario lo pide.
    [switch]$SkipBootCheck,
    # Escenario(s) de la prueba de arranque (relativos al proyecto); manda sobre buildinfo bootScenarios y project.json bootCheck.
    [string[]]$BootScenario,
    # Runs the ROM checks (sha, stale, variant) and stops before touching the network.
    [switch]$DryRun,
    # Permite subir una ROM de mas de 10 MB que no sea una ROM parcial de build-partial-rom.ps1 (el juego completo); sin el, se rechaza para no mandarlo en lugar de la mini ROM.
    [switch]$FullRom,
    # Salta el chequeo previo de project.json "preUploadCheck"; solo si el usuario lo pide.
    [switch]$SkipPreUploadCheck,
    [string]$HostName,
    [int]$Port,
    [string]$RemoteDirectory,
    # Defaults to romUploadName from the project's .ds-game-dev/project.json.
    [string]$RemoteName,
    [string]$User,
    [string]$Password
)

$ErrorActionPreference = 'Stop'
# Salida en UTF-8 (acentos de los mensajes y de uploadInstructions).
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch { }
# Terse failure: one line, no PowerShell stack trace (every line costs the caller tokens).
function Stop-Ds([string]$Message) { Write-Output $Message; exit 1 }
if (-not $ConfirmUpload -and -not $DryRun) { throw 'La subida requiere -ConfirmUpload y confirmacion explicita del usuario.' }
. (Join-Path $PSScriptRoot 'ftp-common.ps1')
. (Join-Path $PSScriptRoot 'project-common.ps1')

$overrides = @{}
$paramMap = @{ HostName = 'host'; Port = 'port'; RemoteDirectory = 'remoteDirectory'; RemoteName = 'remoteName'; User = 'user'; Password = 'password' }
foreach ($name in $paramMap.Keys) { if ($PSBoundParameters.ContainsKey($name)) { $overrides[$paramMap[$name]] = $PSBoundParameters[$name] } }
$ftp = Get-DsFtpSettings -ProjectPath $ProjectPath -Overrides $overrides

$projectFull = (Resolve-Path -LiteralPath $ProjectPath).Path.TrimEnd('\')
$config = Get-DsProjectConfig $projectFull
if (-not $RomPath) { $RomPath = Get-DsRomPath $config $projectFull }
if (-not $RomPath) { throw 'Falta -RomPath (o "rom" en .ds-game-dev/project.json).' }

$rom = (Resolve-Path -LiteralPath $RomPath).Path
$romItem = Get-Item -LiteralPath $rom
$localSize = $romItem.Length
$romAge = [int]((Get-Date) - $romItem.LastWriteTime).TotalMinutes
$base = "$(Get-DsFtpBase $ftp)$($ftp.remoteDirectory)"
$remote = "$base/$($ftp.remoteName)"

# Guarda de tamano: una ROM de mas de 10 MB que no sea parcial (marca <rom>.partial.json con su sha, que deja build-partial-rom.ps1) es el juego completo y exige -FullRom.
if ($localSize -gt 10MB -and -not $FullRom) {
    $isPartial = $false
    $markPath = "$rom.partial.json"
    if (Test-Path -LiteralPath $markPath) {
        try {
            $mark = Get-Content -Raw -LiteralPath $markPath | ConvertFrom-Json
            $isPartial = ("$($mark.romSha256)".ToLowerInvariant() -eq (Get-FileHash -LiteralPath $rom -Algorithm SHA256).Hash.ToLowerInvariant())
        } catch { $isPartial = $false }
    }
    if (-not $isPartial) {
        $mb = [math]::Round($localSize / 1MB, 1)
        Stop-Ds "Esta ROM es el juego completo ($mb MB). Si querias probar algo concreto usa la mini ROM; para subir el juego completo anade -FullRom"
    }
}

# A stale ROM or one from another checkout is the usual reason the user sees
# "the DS doesn't have my changes"; refuse before touching the network.
if (-not $rom.StartsWith("$projectFull\", [StringComparison]::OrdinalIgnoreCase)) {
    Write-Warning "La ROM no esta dentro de ${projectFull}: comprueba que es la del worktree en el que trabajas."
}
$variant = 'unknown'
$infoPath = Get-DsBuildInfoPath $projectFull $rom
if (Test-Path -LiteralPath $infoPath) {
    $info = Get-Content -Raw -LiteralPath $infoPath | ConvertFrom-Json
    $variant = "$($info.variant)"
    $sha = (Get-FileHash -LiteralPath $rom -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($sha -ne "$($info.romSha256)".ToLowerInvariant()) {
        Stop-Ds "ROM_UNKNOWN: $rom no coincide con la ROM registrada por build-project.ps1 (sha distinto). Recompila antes de subir."
    }
    $template = Get-DsTemplatePath $config $projectFull
    $newest = $null
    foreach ($f in (Get-DsInputFiles $config $projectFull $template)) {
        if ($null -eq $newest -or $f.LastWriteTimeUtc -gt $newest.LastWriteTimeUtc) { $newest = $f }
    }
    $recorded = [DateTime]::Parse($info.inputsNewestUtc, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
    if ($newest -and $newest.LastWriteTimeUtc -gt $recorded) {
        Stop-Ds "ROM_STALE: $($newest.FullName) es mas reciente que la ultima build. Recompila con build-project.ps1 antes de subir."
    }
} else {
    Write-Warning 'Sin buildinfo para esta ROM (no la produjo build-project.ps1): comprobacion de frescura limitada.'
    $newestCopy = $null
    foreach ($item in @($config.copy)) {
        if (-not $item) { continue }
        $src = Join-Path $projectFull $item.source
        if (-not (Test-Path -LiteralPath $src)) { continue }
        $cands = if (Test-Path -LiteralPath $src -PathType Container) { Get-ChildItem -LiteralPath $src -Recurse -File -Force } else { Get-Item -LiteralPath $src }
        foreach ($c in $cands) { if ($null -eq $newestCopy -or $c.LastWriteTime -gt $newestCopy.LastWriteTime) { $newestCopy = $c } }
    }
    if ($newestCopy -and $newestCopy.LastWriteTime -gt $romItem.LastWriteTime) {
        Stop-Ds "ROM_STALE: $($newestCopy.FullName) es mas reciente que $rom. Recompila con build-project.ps1 antes de subir."
    }
}
if ($variant -ne 'default') {
    Write-Warning "ROM de variante '$variant' (perf/debug), no la de produccion: avisa al usuario de que es esa."
}

# Recibo de encendido (project.json "bootReceipt"): obligatorio para el juego completo (-FullRom) y para las variantes
# listadas en bootReceipt.scenarios (por buildinfo o por el "contract" de <rom>.partial.json). No hay parametro para saltarlo.
function Test-DsReceiptRequired {
    if (-not $config.bootReceipt) { return $false }
    return ($FullRom -or [bool](Get-DsReceiptScenario))
}

# Escenario declarado para esta ROM en bootReceipt.scenarios: por variante o, sin buildinfo o renombrada, por el
# contrato de su marca de ROM parcial. '' si no hay. Marca ilegible: la trata la guarda de tamano.
function Get-DsReceiptScenario {
    $names = @("$variant")
    try {
        $contract = "$((Get-Content -Raw -Encoding UTF8 -LiteralPath "$rom.partial.json" -ErrorAction Stop | ConvertFrom-Json).contract)"
        $names += ($contract -split '[\\/]')[-1] -replace '\.txt$', ''
    } catch { }
    foreach ($n in $names) {
        $p = @($config.bootReceipt.scenarios.PSObject.Properties | Where-Object { $_.Name -eq $n })
        if ($p.Count) { return "$($p[0].Value)" }
    }
    return ''
}

$receipt = $null
# Corta con Stop-Ds si <rom>.encendido.json no vale para los bytes actuales de la ROM; si vale, lo deja en $script:receipt.
function Assert-DsBootReceipt {
    $path = "$rom.encendido.json"
    $how = "Obtenlo ejecutando en la carpeta $projectFull este comando:`n  $($config.bootReceipt.command) `"$rom`""
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        Stop-Ds "BOOT_RECEIPT_MISSING: esta ROM no tiene recibo de encendido ($path): no consta que arranque. No se sube.`n$how"
    }
    try { $r = Get-Content -Raw -Encoding UTF8 -LiteralPath $path | ConvertFrom-Json } catch { $r = $null }
    if (-not $r -or -not $r.romSha256) {
        Stop-Ds "BOOT_RECEIPT_INVALID: el recibo de encendido ($path) no se puede leer o no lleva romSha256. No se sube.`n$how"
    }
    if ("$($r.resultado)" -cne 'PASS') {
        Stop-Ds "BOOT_RECEIPT_INVALID: la prueba de encendido de esta ROM no paso (resultado='$($r.resultado)' en $path). No se sube: arregla el fallo y repitela.`n$how"
    }
    if ((Get-FileHash -LiteralPath $rom -Algorithm SHA256).Hash.ToLowerInvariant() -ne "$($r.romSha256)".ToLowerInvariant()) {
        Stop-Ds "BOOT_RECEIPT_MISMATCH: el recibo de encendido es de otra ROM (la ROM cambio despues de probarla). No se sube.`n$how"
    }
    # La prueba tiene que ser la vigente: mismo escenario declarado y mismo contenido.
    $declared = Get-DsReceiptScenario
    if ($declared) {
        $file = Join-Path $projectFull $declared
        $now = if (Test-Path -LiteralPath $file -PathType Leaf) { (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash } else { '' }
        if ("$($r.escenario)" -ne $declared -or -not $now -or "$($r.escenarioSha256)" -ne $now) {
            Stop-Ds "BOOT_RECEIPT_OUTDATED: la prueba de encendido ($declared) cambio despues de este recibo. No se sube: repitela.`n$how"
        }
    }
    $script:receipt = $r
}

if (Test-DsReceiptRequired) { Assert-DsBootReceipt }
elseif ($FullRom -and -not $config.bootReceipt) { Write-Warning 'NO_BOOT_RECEIPT: el proyecto no declara "bootReceipt" en project.json; el juego completo se sube sin recibo de encendido.' }

# Chequeo previo del proyecto, tras sha/stale (project.json "preUploadCheck": {command:[...], when:"fullRom"|"always"}), tambien en -DryRun.
$puc = $config.preUploadCheck
if ($puc -and -not $SkipPreUploadCheck -and @($puc.command).Count -gt 0 -and ("$($puc.when)" -eq 'always' -or ("$($puc.when)" -eq 'fullRom' -and $FullRom))) {
    $pucCmd = @($puc.command | ForEach-Object { "$_" }) + @('--rom', $rom)
    Push-Location -LiteralPath $projectFull
    $ErrorActionPreference = 'Continue'
    try { $pucOut = @(& $pucCmd[0] @($pucCmd | Select-Object -Skip 1) 2>&1 | ForEach-Object { "$_" }); $pucExit = $LASTEXITCODE }
    catch { $pucOut = @("$_"); $pucExit = 127 }
    $ErrorActionPreference = 'Stop'
    Pop-Location
    if ($pucExit -ne 0) {
        $pucOut | Select-Object -Last 40 | ForEach-Object { Write-Output $_ }
        Stop-Ds "PRE_UPLOAD_CHECK_FAILED exit=$pucExit comando=$($pucCmd -join ' ')"
    }
    Write-Output "PRE_UPLOAD_CHECK_OK comando=$($pucCmd -join ' ')"
} elseif ($puc -and $SkipPreUploadCheck) {
    Write-Warning 'PRE_UPLOAD_CHECK_SKIPPED: chequeo previo omitido por -SkipPreUploadCheck.'
}

# El chequeo pudo recompilar la ROM: releer tamano, edad y buildinfo, y volver a comprobar el sha.
$romItem = Get-Item -LiteralPath $rom
$localSize = $romItem.Length
$romAge = [int]((Get-Date) - $romItem.LastWriteTime).TotalMinutes
if ($info -and (Test-Path -LiteralPath $infoPath)) {
    $info = Get-Content -Raw -LiteralPath $infoPath | ConvertFrom-Json
    $sha2 = (Get-FileHash -LiteralPath $rom -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($sha2 -ne "$($info.romSha256)".ToLowerInvariant()) { Stop-Ds "ROM_UNKNOWN: $rom no coincide con la ROM registrada por build-project.ps1 tras el chequeo previo. Recompila antes de subir." }
    $variant = "$($info.variant)"
}
# Otra vez: el chequeo previo pudo cambiar la ROM.
if (Test-DsReceiptRequired) { Assert-DsBootReceipt }

# Conexion previa (tambien en -DryRun), antes de la prueba de arranque larga: TCP con timeout de 10 s, sin reintentos.
# Sin -HostName, si falla se escanea la /24 de cada IPv4 local (<=10 s) por si la DS cambio de IP (DHCP).
$hostTried = $ftp.host
try { Assert-DsFtpReachable -Settings $ftp -TimeoutMs 10000 }
catch {
    $found = @()
    $subnetText = ''
    if (-not $PSBoundParameters.ContainsKey('HostName')) {
        $subnetText = ' y la subred ' + ((Get-DsLocalSubnets | ForEach-Object { "$($_.prefix).0/24" }) -join ', ')
        $found = @(Find-DsFtpHost -Port $ftp.port -TimeoutMs 8000)
    }
    if ($found.Count -eq 1) {
        $ftp.host = $found[0]
        Save-DsLearnedHost $found[0]
        $base = "$(Get-DsFtpBase $ftp)$($ftp.remoteDirectory)"
        $remote = "$base/$($ftp.remoteName)"
        Write-Output "La DS esta ahora en $($found[0]) (guardado)"
    } elseif ($found.Count -gt 1) {
        Stop-Ds "Varios equipos responden en el puerto $($ftp.port) ($($found -join ', ')); no se sabe cual es la DS. Pasa -HostName. FTP_UNREACHABLE"
    } else {
        Stop-Ds "La DS no responde por FTP (no conecta a $($ftp.host):$($ftp.port) en 10 s): abre ftpd.nds en la consola y vuelve a intentarlo. probé $hostTried$subnetText. FTP_UNREACHABLE"
    }
}

# Boot check: run the project's smoke scenario on this exact ROM before any FTP.
$buildTag = if ($info) { "$($info.buildTag)" } else { '' }
if ($SkipBootCheck) {
    Write-Warning 'BOOT_CHECK_SKIPPED: prueba de arranque omitida por -SkipBootCheck.'
} else {
    # Precedence: -BootScenario > buildinfo bootScenarios (mini ROM) > project.json bootCheck (default variant only).
    $bcList = @()
    if ($BootScenario) { $bcList = @($BootScenario | ForEach-Object { "$_".Split(',') } | Where-Object { $_ }) }
    elseif ($info -and @($info.bootScenarios | Where-Object { $_ }).Count -gt 0) { $bcList = @($info.bootScenarios | Where-Object { $_ }) }
    elseif ($variant -eq 'default' -and $config.bootCheck -and $config.bootCheck.scenario) { $bcList = @("$($config.bootCheck.scenario)") }
    if ($bcList.Count -eq 0 -and $variant -ne 'default' -and -not $receipt) {
        Stop-Ds 'BOOT_CHECK_FAILED: mini ROM sin escenario de arranque: pasa -BootScenario'
    }
    if ($bcList.Count -eq 0 -and $receipt) {
        Write-Output "BOOT_CHECK_OK cubierto por el recibo de encendido ($($receipt.escenario))"
    } elseif ($bcList.Count -eq 0) {
        Write-Output 'NO_BOOT_CHECK: el proyecto no declara "bootCheck" en project.json; la ROM no se ha probado antes de subir.'
    } else {
        $bcStamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $bcNames = $bcList -join ','
        $allShots = @()
        $n = 0
        foreach ($sc in $bcList) {
            $n++
            $bcScenario = if ([IO.Path]::IsPathRooted($sc)) { $sc } else { Join-Path $projectFull $sc }
            if (-not (Test-Path -LiteralPath $bcScenario)) { Stop-Ds "BOOT_CHECK_FAILED: no existe el escenario $bcScenario" }
            $bcOut = Join-Path $projectFull ('artifacts\bootcheck\' + $bcStamp + '-' + $n)
            $bcLog = & (Join-Path $PSScriptRoot 'run-scenario.ps1') -ScenarioPath $bcScenario -ProjectPath $projectFull -RomPath $rom -OutputPath $bcOut 2>&1 | ForEach-Object { "$_" }
            $bcExit = $LASTEXITCODE
            $bcLog | Select-Object -Last 15 | ForEach-Object { Write-Output $_ }
            $shots = @(Get-ChildItem -LiteralPath $bcOut -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -eq '.png' } | Select-Object -ExpandProperty FullName)
            $allShots += $shots
            $shotList = if ($shots.Count) { ($shots | Select-Object -First 8) -join '; ' } else { "(sin capturas) salida: $bcOut" }
            if ($bcExit -ne 0) { Stop-Ds "BOOT_CHECK_FAILED exit=$bcExit scenario=$sc capturas: $shotList" }
        }
        $shotList = if ($allShots.Count) { ($allShots | Select-Object -First 8) -join '; ' } else { '(sin capturas)' }
        Write-Output "BOOT_CHECK_OK scenarios=$bcNames capturas: $shotList"
    }
}

# Justo antes de transferir (la prueba de arranque tarda minutos).
if (Test-DsReceiptRequired) {
    Assert-DsBootReceipt
    Write-Output "BOOT_RECEIPT_OK escenario=$($receipt.escenario) variante=$($receipt.variante) buildTag=$($receipt.buildTag) fecha=$($receipt.fecha) recibo=$rom.encendido.json"
}

if ($DryRun) {
    Write-Output "FTP_UPLOAD_RESULT=DRYRUN remote=$remote size=$localSize age_min=$romAge variant=$variant buildTag=$buildTag checks=OK"
    exit 0
}

# Segunda comprobacion: la prueba de arranque puede tardar minutos y ftpd.nds cerrarse entretanto.
try { Assert-DsFtpReachable -Settings $ftp } catch { Stop-Ds "La DS dejo de responder durante la prueba de arranque: abre ftpd.nds y vuelve a intentarlo. FTP_UNREACHABLE" }
$curl = Get-Command curl.exe -ErrorAction Stop
Write-Host "Subiendo $rom ($localSize bytes, compilada hace $romAge min) a $remote"

# Windows PowerShell 5.1 turns any stderr line of a native command into a
# terminating NativeCommandError under 'Stop', even on success; curl's result
# is judged by its exit code instead, and --silent drops the progress meter.
$auth = "$($ftp.user):$($ftp.password)"
$ErrorActionPreference = 'Continue'
& $curl.Source --connect-timeout 8 --max-time $MaxTimeSeconds --fail --silent --show-error --ftp-pasv --user $auth --upload-file $rom $remote 2>&1 | ForEach-Object { "$_" }
$uploadExit = $LASTEXITCODE
$head = if ($uploadExit -eq 0) { & $curl.Source --connect-timeout 8 --max-time 20 --fail --silent --show-error --ftp-pasv --user $auth --head $remote 2>&1 | ForEach-Object { "$_" } }
$headExit = $LASTEXITCODE
$ErrorActionPreference = 'Stop'

if ($uploadExit -ne 0) { Stop-Ds "FTP fallo (curl exit $uploadExit) subiendo a $remote. Conecto pero la transferencia fue lenta o se corto (timeout 28 = lenta/cortada, no es que no conecte): comprueba la red o que ftpd.nds siga abierto en la DS." }
$remoteSize = if (($head -join "`n") -match '(?im)^Content-Length:\s*(\d+)') { [long]$Matches[1] } else { -1 }
if ($headExit -ne 0 -or $remoteSize -ne $localSize) {
    Stop-Ds "La subida no pudo verificarse: tamano remoto $remoteSize frente a local $localSize en $remote."
}

# Report which build went up, so the user can tell it apart from older ROMs.
$romDir = Split-Path -Parent $rom
$ErrorActionPreference = 'Continue'
$commit = (& git -C $romDir rev-parse --short HEAD 2>$null)
$branch = (& git -C $romDir rev-parse --abbrev-ref HEAD 2>$null)
$dirty = (& git -C $romDir status --porcelain --untracked-files=no 2>$null | Measure-Object).Count
$ErrorActionPreference = 'Stop'
$state = if (-not $commit) { 'sin git' } elseif ($dirty -gt 0) { "$dirty-cambios-sin-commit" } else { 'limpio' }

Write-Output "FTP_UPLOAD_RESULT=PASS remote=$remote size=$remoteSize age_min=$romAge variant=$variant buildTag=$buildTag branch=$branch commit=$commit tree=$state"
if ($config.uploadInstructions) {
    Write-Output 'CÓMO PROBARLA:'
    Write-Output "$($config.uploadInstructions)"
}
exit 0
