# Shared project helpers (dot-sourced by build-project, upload-rom, validate-gdb...).

# Paths with accents reach the caller whole.
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch { }

# A relative ROM is the project's own; a path with folders may also start at the current one.
function Resolve-DsRelativeRom([string]$Project, [string]$Rom) {
    if (-not [IO.Path]::IsPathRooted($Rom)) {
        $own = Join-Path $Project $Rom
        if ($Rom -notmatch '[\\/]' -or (Test-Path -LiteralPath $own -PathType Leaf)) { return $own }
    }
    return $Rom
}

function Get-DsProjectConfig {
    param([Parameter(Mandatory)] [string]$Project)
    $path = Join-Path $Project '.ds-game-dev\project.json'
    if (-not (Test-Path -LiteralPath $path)) { throw "Falta el contrato del proyecto: $path" }
    return (Get-Content -Raw -Encoding UTF8 -LiteralPath $path | ConvertFrom-Json)
}

function Get-DsTemplatePath {
    param([Parameter(Mandatory)] $Config, [Parameter(Mandatory)] [string]$Project)
    if ($Config.buildTemplate -eq 'skill-default') {
        return (Join-Path (Split-Path -Parent $PSScriptRoot) 'templates\blocksds-test')
    }
    return (Join-Path $Project $Config.buildTemplate)
}

# Files that feed the ROM: template, copy entries, project.json (+ icon).
# Used by build-project (to sync) and upload-rom (to detect stale ROMs).
function Get-DsInputFiles {
    param([Parameter(Mandatory)] $Config, [Parameter(Mandatory)] [string]$Project, [Parameter(Mandatory)] [string]$Template)
    $files = New-Object System.Collections.Generic.List[object]
    if (Test-Path -LiteralPath $Template) {
        foreach ($f in Get-ChildItem -LiteralPath $Template -Recurse -File -Force) { $files.Add($f) }
    }
    foreach ($item in @($Config.copy)) {
        if (-not $item) { continue }
        $src = Join-Path $Project $item.source
        if (-not (Test-Path -LiteralPath $src)) { continue }
        if (Test-Path -LiteralPath $src -PathType Container) {
            foreach ($f in Get-ChildItem -LiteralPath $src -Recurse -File -Force) { $files.Add($f) }
        } else { $files.Add((Get-Item -LiteralPath $src -Force)) }
    }
    if ($Config.icon) {
        $icon = Join-Path $Project $Config.icon
        if (Test-Path -LiteralPath $icon) { $files.Add((Get-Item -LiteralPath $icon -Force)) }
    }
    $files.Add((Get-Item -LiteralPath (Join-Path $Project '.ds-game-dev\project.json') -Force))
    return ,$files
}

function Get-DsRomPath {
    param([Parameter(Mandatory)] $Config, [Parameter(Mandatory)] [string]$Project)
    if ($Config.rom) { return (Join-Path $Project $Config.rom) }
    return (Join-Path $Project 'game.nds')
}

function Get-DsBuildInfoPath {
    param([Parameter(Mandatory)] [string]$Project, [Parameter(Mandatory)] [string]$RomPath)
    $stem = [IO.Path]::GetFileNameWithoutExtension($RomPath)
    return (Join-Path $Project ".ds-game-dev\build\out\$stem.buildinfo.json")
}

# Escenario de la prueba de encendido declarado para una ROM en bootReceipt.scenarios: por variante o por el contrato
# de su marca de ROM parcial (<rom>.partial.json). '' si no hay.
function Get-DsReceiptScenario($Config, [string]$Variant, [string]$Rom) {
    if (-not $Config.bootReceipt -or -not $Config.bootReceipt.scenarios) { return '' }
    $names = @($Variant)
    try {
        $mark = Get-Content -Raw -Encoding UTF8 -LiteralPath "$Rom.partial.json" -ErrorAction Stop | ConvertFrom-Json
        $contract = ("$($mark.contract)" -split '[\\/]')[-1] -replace '\.txt$', ''
        # Una ROM parcial vigente no lleva los archivos del juego completo: no le vale el escenario de 'default'.
        $current = "$($mark.romSha256)" -eq (Get-FileHash -LiteralPath $Rom -Algorithm SHA256).Hash
        if ($current) { $names = @($contract) + @($Variant | Where-Object { $_ -ne 'default' }) }
    } catch { }
    foreach ($n in $names) {
        $p = @($Config.bootReceipt.scenarios.PSObject.Properties | Where-Object { $_.Name -eq $n })
        if ($p.Count) { return "$($p[0].Value)" }
    }
    return ''
}
