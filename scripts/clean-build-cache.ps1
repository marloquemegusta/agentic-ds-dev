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

$targets = @()   # @{ kind; name; why }
if ($ProjectPath) {
    $project = $ProjectPath
    if (Test-Path -LiteralPath $ProjectPath) { $project = (Resolve-Path -LiteralPath $ProjectPath).Path }
    $project = $project.TrimEnd('\')
    $hash = [BitConverter]::ToString([Security.Cryptography.SHA1]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($project.ToLowerInvariant()))).Replace('-', '').Substring(0, 10).ToLowerInvariant()
    foreach ($c in @(docker ps -a --filter "name=^dsb-$hash-" --format '{{.Names}}')) { if ($c) { $targets += @{ kind = 'container'; name = $c; why = "worktree $project" } } }
    foreach ($v in @(docker volume ls --filter "name=dsbuild-$hash-" --format '{{.Name}}')) { if ($v -and $v -like "dsbuild-$hash-*") { $targets += @{ kind = 'volume'; name = $v; why = "worktree $project" } } }
}
if ($Orphans) {
    $limit = [DateTime]::UtcNow.AddDays(-7)
    # Contenedores: etiqueta dsbuild.path; sin etiqueta, parados >7 dias.
    foreach ($line in @(docker ps -a --filter 'name=^dsb-' --format '{{.Names}}|{{.Label \"dsbuild.path\"}}|{{.State}}')) {
        if (-not $line) { continue }
        $n, $path, $state = $line.Split('|')
        if (-not $n.StartsWith('dsb-')) { continue }
        if ($path) {
            if (-not (Test-Path -LiteralPath $path)) { $targets += @{ kind = 'container'; name = $n; why = "worktree desaparecido: $path" } }
        } elseif ($state -ne 'running') {
            $fin = docker inspect $n --format '{{.State.FinishedAt}}' 2>$null
            $dt = [DateTime]::MinValue
            if ([DateTime]::TryParse("$fin", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$dt) -and $dt -lt $limit) {
                $targets += @{ kind = 'container'; name = $n; why = "sin etiqueta, parado desde $($dt.ToString('yyyy-MM-dd'))" }
            }
        }
    }
    # Volumenes: etiqueta; sin etiqueta, solo si su contenedor homonimo (dsb-<resto>) ya no existe y el volumen tiene >7 dias.
    foreach ($line in @(docker volume ls --filter 'name=dsbuild-' --format '{{.Name}}|{{.Label \"dsbuild.path\"}}')) {
        if (-not $line) { continue }
        $n, $path = $line.Split('|')
        if (-not $n.StartsWith('dsbuild-')) { continue }
        if ($path) {
            if (-not (Test-Path -LiteralPath $path)) { $targets += @{ kind = 'volume'; name = $n; why = "worktree desaparecido: $path" } }
        } else {
            $ctr = 'dsb-' + $n.Substring('dsbuild-'.Length)
            docker inspect $ctr *> $null
            if ($LASTEXITCODE -eq 0) { continue }   # el contenedor existe: lo decide el contenedor
            $created = docker volume inspect $n --format '{{.CreatedAt}}' 2>$null
            $dt = [DateTime]::MinValue
            if ([DateTime]::TryParse("$created", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$dt) -and $dt -lt $limit) {
                $targets += @{ kind = 'volume'; name = $n; why = "sin etiqueta ni contenedor, creado $($dt.ToString('yyyy-MM-dd'))" }
            }
        }
    }
}

# Sin duplicados; contenedores antes que volumenes (un volumen en uso no se puede borrar).
$seen = @{}
$ordered = @($targets | Where-Object { $k = "$($_.kind):$($_.name)"; if ($seen[$k]) { $false } else { $seen[$k] = $true; $true } } | Sort-Object { if ($_.kind -eq 'container') { 0 } else { 1 } })
foreach ($t in $ordered) {
    if ($DryRun) { Write-Output "DRYRUN $($t.kind) $($t.name) ($($t.why))"; continue }
    if ($t.kind -eq 'container') { docker rm -f $t.name *> $null } else { docker volume rm -f $t.name *> $null }
    $res = if ($LASTEXITCODE -eq 0) { 'BORRADO' } else { 'FALLO' }
    Write-Output "$res $($t.kind) $($t.name) ($($t.why))"
}
Write-Output "CLEAN_BUILD_CACHE=$(if ($DryRun) { 'DRYRUN' } else { 'DONE' }) candidatos=$($ordered.Count)"
exit 0
