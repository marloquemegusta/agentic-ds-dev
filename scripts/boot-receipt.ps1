# Prueba de encendido de una ROM: pasa su escenario y, solo si sale bien, deja <rom>.encendido.json,
# el recibo que upload-rom.ps1 exige (project.json "bootReceipt"). No hay forma de saltarse la prueba.
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string]$ProjectPath,
    [string]$RomPath
)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch { }
. (Join-Path $PSScriptRoot 'project-common.ps1')
function Stop-Receipt([string]$Message) { Write-Output "DS_BOOT_RECEIPT=FAIL $Message Sin recibo."; exit 1 }
trap { Stop-Receipt "error inesperado: $($_.Exception.Message)" }
function Get-Sha([string]$Path) { return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }

$root = (Resolve-Path -LiteralPath $ProjectPath).Path.TrimEnd('\')
$config = Get-DsProjectConfig $root
if (-not $RomPath) { $RomPath = Get-DsRomPath $config $root }
if (-not [IO.Path]::IsPathRooted($RomPath) -and -not (Test-Path -LiteralPath $RomPath)) { $RomPath = Join-Path $root $RomPath }
if (-not (Test-Path -LiteralPath $RomPath -PathType Leaf)) { Stop-Receipt "no existe la ROM $RomPath." }
$rom = (Resolve-Path -LiteralPath $RomPath).Path
$receipt = "$rom.encendido.json"
# Lo primero: un recibo viejo no sobrevive a una prueba que falle.
if (Test-Path -LiteralPath $receipt) { Remove-Item -LiteralPath $receipt -Force }

$infoPath = Get-DsBuildInfoPath $root $rom
if (-not (Test-Path -LiteralPath $infoPath)) { Stop-Receipt "la ROM no tiene buildinfo ($infoPath): compila con build-project.ps1." }
$info = Get-Content -Raw -Encoding UTF8 -LiteralPath $infoPath | ConvertFrom-Json
$sha = Get-Sha $rom
if ("$($info.romSha256)".ToLowerInvariant() -ne $sha) { Stop-Receipt 'la ROM no es la de la ultima compilacion: vuelve a compilar.' }
$variant = if ($info.variant) { "$($info.variant)" } else { 'default' }

# El declarado para la ROM o, si no hay, los escenarios con los que se compilo.
$declared = Get-DsReceiptScenario $config $variant $rom
$list = @(if ($declared) { $declared } else { $info.bootScenarios | Where-Object { $_ } })
if (-not $list.Count) { Stop-Receipt "la variante '$variant' no tiene prueba de encendido: declarala en bootReceipt.scenarios de project.json o compila con -BootScenario." }

$out = Join-Path $root "artifacts\encendido\$([IO.Path]::GetFileNameWithoutExtension($rom))-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
$shas = @()
foreach ($scenario in $list) {
    $path = if ([IO.Path]::IsPathRooted($scenario)) { $scenario } else { Join-Path $root $scenario }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { Stop-Receipt "no existe el escenario $path." }
    $shas += Get-Sha $path
    # *>&1: el resultado sale por Write-Host.
    $log = @(& (Join-Path $PSScriptRoot 'run-scenario.ps1') -ScenarioPath $path -ProjectPath $root -RomPath $rom -OutputPath (Join-Path $out "$($shas.Count)") *>&1 | ForEach-Object { "$_" })
    $exit = $LASTEXITCODE
    $states = @($log | Where-Object { $_ -match 'DSM_SCENARIO_RESULT=' })
    if ($exit -ne 0 -or $states.Count -ne 1 -or $states[0] -notmatch 'DSM_SCENARIO_RESULT=PASS\b') {
        $log | Select-Object -Last 15
        Stop-Receipt "la prueba $scenario no paso (codigo $exit). Capturas: $out."
    }
}
if ((Get-Sha $rom) -ne $sha) { Stop-Receipt 'la ROM cambio mientras se probaba: repite la prueba.' }

$data = [ordered]@{
    romSha256 = $sha; resultado = 'PASS'; variante = $variant
    escenario = $list -join ','; escenarioSha256 = $shas -join ','
    buildTag = "$($info.buildTag)"; fecha = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
}
[IO.File]::WriteAllText($receipt, (($data | ConvertTo-Json) + "`n"), (New-Object Text.UTF8Encoding($false)))
Write-Output "DS_BOOT_RECEIPT=PASS recibo=$receipt escenario=$($data.escenario) capturas=$out"
exit 0
