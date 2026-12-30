# Comprueba con hechos si una ficha se puede dar por hecha. Solo lee.
#   comprueba.ps1 -Rama feat/x [-Base <rama>] [-Proyecto <ruta>]
param([string]$Proyecto, [Parameter(Mandatory)][string]$Rama, [string]$Base)
$ErrorActionPreference = 'Continue'; $mal = @()
. "$PSScriptRoot\comun.ps1"
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch {}
try { $b = Get-Buzon -Proyecto $Proyecto } catch { Write-Output "NO  $($_.Exception.Message)"; exit 1 }
if (-not $b) { Write-Output 'NO  aqui no hay proyecto DS (.ds-game-dev\project.json): usa -Proyecto <ruta>'; exit 1 }
if (-not $b.Git) { Write-Output "NO  $($b.Carpeta) no tiene git"; exit 1 }
$Repo = $b.Repo; if (-not $Base) { $Base = $b.Base }
if (-not $Base) { Write-Output 'NO  no se sabe la rama principal: usa -Base <rama>'; exit 1 }
git -C $Repo show-ref --verify --quiet "refs/heads/$Base"; if ($LASTEXITCODE) { Write-Output "NO  la base $Base no existe"; exit 1 }
git -C $Repo show-ref --verify --quiet "refs/heads/$Rama"
if ($LASTEXITCODE) { Write-Output "AVISO la rama $Rama ya no existe: se borro tras unirla o se perdio. Busca su union: git log --merges --grep $Rama $Base"; exit 1 }
$n = git -C $Repo rev-list --count "refs/heads/$Base..refs/heads/$Rama"; if ($LASTEXITCODE -or "$n" -notmatch '^\d+$') { Write-Output 'NO  git no responde'; exit 1 }
$punta = git -C $Repo rev-parse "refs/heads/$Rama"
if ($n -eq '0' -and @(git -C $Repo rev-list --first-parent -n 3000 "refs/heads/$Base") -contains $punta) { Write-Output "AVISO $Rama no tiene trabajo propio sobre $Base`: o la base salio de ella (bien) o su trabajo nunca se guardo (mal). Miralo"; exit 1 }
if ([int]$n) { $mal += "$n commit(s) sin unir en $Base" }
$ruta = $null; $cur = $null; $poda = $false
foreach ($l in Invoke-BuzonGit $Repo @('worktree', 'list', '--porcelain')) { if ($l -like 'worktree *') { $cur = $l.Substring(9) } elseif ($l -eq "branch refs/heads/$Rama") { $ruta = $cur } }
if ($ruta -and -not (Test-Path -LiteralPath $ruta)) { $poda = $true; $ruta = $null }
if ($ruta) {
    $s = @(git -C $ruta status --porcelain).Count; if ($LASTEXITCODE) { $mal += 'no se pudo leer su copia' } elseif ($s) { $mal += "$s archivo(s) sin guardar" }
}
if ($mal) { Write-Output ("NO  $Rama`: " + ($mal -join '; ')); exit 1 }
Write-Output "SI  $Rama esta unida en $Base, sin archivos sueltos$(if ($ruta) { ". Falta retirar su copia: $ruta" })$(if ($poda) { '. Su copia ya no esta en disco: falta git worktree prune' })"
