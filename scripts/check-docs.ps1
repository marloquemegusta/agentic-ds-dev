# Comprueba los documentos de un juego contra la tabla de references/documentos.md
# (unica fuente de topes): que existan, su tamano, marcas {{...}} y enlaces relativos.
[CmdletBinding()]
param([Parameter(Mandatory)] [string]$ProjectPath)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $ProjectPath).Path.TrimEnd('\')
$tablePath = Join-Path (Split-Path -Parent $PSScriptRoot) 'references\documentos.md'
$optional = @('LORE.md')

$docs = @()
foreach ($line in [IO.File]::ReadAllLines($tablePath)) {
    if ($line -match '^\|\s*`([^`]+)`\s*\|\s*([0-9][0-9.]*|-)\s*\|') {
        $limit = if ($Matches[2] -eq '-') { 0 } else { [int]($Matches[2] -replace '\.', '') }
        $docs += [pscustomobject]@{ Name = $Matches[1]; Limit = $limit }
    }
}
if ($docs.Count -eq 0) { throw "No encuentro la tabla de documentos en $tablePath" }

$failed = $false
$pendingTotal = 0
foreach ($doc in $docs) {
    $path = Join-Path $root $doc.Name
    $limitText = if ($doc.Limit) { "$($doc.Limit)" } else { '-' }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        if ($optional -contains $doc.Name) { Write-Output "DS_DOC=OPCIONAL doc=$($doc.Name) no existe"; continue }
        Write-Output "DS_DOC=FAIL doc=$($doc.Name) falta"
        $failed = $true
        continue
    }
    $text = [IO.File]::ReadAllText($path)
    $words = [regex]::Matches($text, '\S+').Count
    $pending = [regex]::Matches($text, '(?<!`)PENDIENTE:').Count
    $pendingTotal += $pending
    $problems = @()
    if ($doc.Limit -and $words -gt $doc.Limit) { $problems += 'pasa del tope de palabras' }
    # Lo que va en bloques de codigo son ejemplos, ni marcas ni enlaces.
    $prose = [regex]::Replace($text, '(?ms)^[ \t]*(```|~~~).*?^[ \t]*\1', '')
    $marks = @([regex]::Matches($prose, '\{\{[A-Z0-9_]+\}\}') | ForEach-Object { $_.Value } | Select-Object -Unique)
    if ($marks.Count) { $problems += "quedan marcas sin sustituir: $($marks -join ' ')" }
    $prose = [regex]::Replace($prose, '`[^`\r\n]*`', '')
    $broken = @()
    foreach ($m in [regex]::Matches($prose, '\]\(\s*(<[^>\r\n]+>|[^)\s]+)(\s+"[^"\r\n]*")?\s*\)')) {
        $link = $m.Groups[1].Value.Trim('<', '>')
        # URL, ancla o ruta de esta maquina (C:\, ~/): no son enlaces del proyecto.
        if ($link -match '^([A-Za-z][A-Za-z0-9+.-]*:|~[\\/]|#)') { continue }
        $found = $false
        try {
            $file = [Uri]::UnescapeDataString(($link -split '#')[0])
            if (-not $file) { continue }
            $found = Test-Path -LiteralPath (Join-Path (Split-Path -Parent $path) $file)
        } catch { }
        if (-not $found) { $broken += $link }
    }
    if ($broken.Count) { $problems += "enlaces rotos: $($broken -join ' ')" }
    $line = "doc=$($doc.Name) palabras=$words tope=$limitText pendientes=$pending"
    if ($problems.Count) {
        $failed = $true
        Write-Output "DS_DOC=FAIL $line motivo=$($problems -join '; ')"
    } else { Write-Output "DS_DOC=OK $line" }
}
if ($failed) { Write-Output "DS_DOCS=FAIL pendientes=$pendingTotal"; exit 1 }
Write-Output "DS_DOCS=PASS pendientes=$pendingTotal"
exit 0
