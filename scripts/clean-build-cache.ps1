[CmdletBinding()]
param(
    # Borra el contenedor y el volumen de compilacion de este worktree.
    [string]$ProjectPath,
    # Borra los dsb-* / dsbuild-* cuyo worktree ya no existe.
    [switch]$Orphans,
    # Lista sin borrar.
    [switch]$DryRun
)
# Solo toca recursos con prefijo dsb- (contenedores) o dsbuild- (volumenes).
$ErrorActionPreference = 'Continue'
if (-not $ProjectPath -and -not $Orphans) { Write-Output 'CLEAN=ERROR indica -ProjectPath <worktree> o -Orphans'; exit 2 }

# {{.Labels}} (cadena k=v,k=v) en vez de {{.Label "x"}}: las comillas internas se pierden al pasar por PowerShell 5.1.
$fmtCtr = '{{.Names}}|{{.Labels}}|{{.State}}'
$fmtVol = '{{.Name}}|{{.Labels}}'
function Get-LabelPath([string]$Labels) { if ("$Labels" -match '(?:^|,)dsbuild\.path=([^,]*)') { return $Matches[1] } return '' }
$limit = [DateTime]::UtcNow.AddDays(-7)
$hash = $null
if ($ProjectPath) {
    $project = $ProjectPath
    if (Test-Path -LiteralPath $ProjectPath) { $project = (Resolve-Path -LiteralPath $ProjectPath).Path }
    $project = $project.TrimEnd('\')
    $hash = [BitConverter]::ToString([Security.Cryptography.SHA1]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($project.ToLowerInvariant()))).Replace('-', '').Substring(0, 10).ToLowerInvariant()
}
$total = 0
function Remove-Target([string]$Kind, [string]$Name, [string]$Why) {
    $script:total++
    if ($DryRun) { Write-Output "DRYRUN $Kind $Name ($Why)"; return }
    if ($Kind -eq 'container') { docker rm -f $Name *> $null } else { docker volume rm -f $Name *> $null }
    $res = if ($LASTEXITCODE -eq 0) { 'BORRADO' } else { 'FALLO' }
    Write-Output "$res $Kind $Name ($Why)"
}

# Pasada 1: contenedores (solo prefijo dsb-).
$gone = @{}
foreach ($line in @(docker ps -a --filter 'name=^dsb-' --format $fmtCtr)) {
    if (-not $line) { continue }
    $n, $labels, $state = $line.Split('|'); $path = Get-LabelPath $labels
    if (-not $n.StartsWith('dsb-')) { continue }
    $why = $null
    if ($hash -and $n.StartsWith("dsb-$hash-")) { $why = "worktree $project" }
    elseif ($Orphans) {
        if ($path) { if (-not (Test-Path -LiteralPath $path)) { $why = "worktree desaparecido: $path" } }
        elseif ($state -ne 'running') {
            $fin = docker inspect $n --format '{{.State.FinishedAt}}' 2>$null
            $dt = [DateTime]::MinValue
            if ([DateTime]::TryParse("$fin", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$dt) -and $dt -lt $limit) { $why = "sin etiqueta, parado desde $($dt.ToString('yyyy-MM-dd'))" }
        }
    }
    if ($why) { $gone[$n] = $true; Remove-Target 'container' $n $why }
}

# Pasada 2: volumenes (solo prefijo dsbuild-); un volumen sin etiqueta es huerfano si su contenedor ya no existe y tiene >7 dias.
$existing = @{}
foreach ($c in @(docker ps -a --filter 'name=^dsb-' --format '{{.Names}}')) { if ($c -and -not $gone[$c]) { $existing[$c] = $true } }
foreach ($line in @(docker volume ls --filter 'name=dsbuild-' --format $fmtVol)) {
    if (-not $line) { continue }
    $n, $labels = $line.Split('|'); $path = Get-LabelPath $labels
    if (-not $n.StartsWith('dsbuild-')) { continue }
    $why = $null
    if ($hash -and $n.StartsWith("dsbuild-$hash-")) { $why = "worktree $project" }
    elseif ($Orphans) {
        if ($path) { if (-not (Test-Path -LiteralPath $path)) { $why = "worktree desaparecido: $path" } }
        elseif (-not $existing['dsb-' + $n.Substring('dsbuild-'.Length)]) {
            $created = docker volume inspect $n --format '{{.CreatedAt}}' 2>$null
            $dt = [DateTime]::MinValue
            if ([DateTime]::TryParse("$created", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$dt) -and $dt -lt $limit) { $why = "sin etiqueta ni contenedor, creado $($dt.ToString('yyyy-MM-dd'))" }
        }
    }
    if ($why) { Remove-Target 'volume' $n $why }
}
Write-Output "CLEAN_BUILD_CACHE=$(if ($DryRun) { 'DRYRUN' } else { 'DONE' }) candidatos=$total"
exit 0
