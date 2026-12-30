# El proyecto DS y su tablero de buzon.
#   proyecto.ps1 [-Proyecto <ruta>]        datos del proyecto (0 con tablero, 1 SIN TABLERO, 2 sin proyecto)
#   proyecto.ps1 -Lista                    proyectos con tablero registrados en esta maquina
#   proyecto.ps1 -Tablero <slug> -Url <https://...> [-Rama <rama>] [-Cambia] [-IniciaGit]
#                                          escribe inbox en project.json de la copia principal y lo commitea
[CmdletBinding()]
param([string]$Proyecto, [switch]$Lista, [string]$Tablero, [string]$Url, [string]$Rama, [switch]$Cambia, [switch]$IniciaGit)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\comun.ps1"
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch {}

function Fin([string]$Texto, [int]$Codigo) { Write-Output $Texto; exit $Codigo }

# Posicion y largo del valor de la clave "inbox" de primer nivel; $null si no esta.
function Find-Inbox([string]$t) {
    $d = 0
    $cad = [regex]'\G"(?:[^"\\]|\\.)*"'
    for ($i = 0; $i -lt $t.Length; $i++) {
        $c = $t[$i]
        if ($c -eq '"') {
            $m = $cad.Match($t, $i)
            if (-not $m.Success) { return $null }
            $i += $m.Length - 1
            if ($d -ne 1 -or $m.Value -cne '"inbox"') { continue }
            $sep = ([regex]'\G\s*:\s*').Match($t, $i + 1)
            if (-not $sep.Success) { continue }
            $a = $i + 1 + $sep.Length
            if ($t[$a] -ne '{' -and $t[$a] -ne '[') {
                $v = ([regex]'\G(?:"(?:[^"\\]|\\.)*"|[^,}\]\s]+)').Match($t, $a)
                return @{ Inicio = $a; Largo = $v.Length }
            }
            $n = 0
            for ($k = $a; $k -lt $t.Length; $k++) {
                if ($t[$k] -eq '"') { $s = $cad.Match($t, $k); if (-not $s.Success) { return $null }; $k += $s.Length - 1 }
                elseif ($t[$k] -eq '{' -or $t[$k] -eq '[') { $n++ }
                elseif ($t[$k] -eq '}' -or $t[$k] -eq ']') { $n--; if ($n -eq 0) { return @{ Inicio = $a; Largo = $k - $a + 1 } } }
            }
            return $null
        }
        elseif ($c -eq '{' -or $c -eq '[') { $d++ }
        elseif ($c -eq '}' -or $c -eq ']') { $d-- }
    }
    $null
}
function Json($v) { ConvertTo-Json -InputObject $v -Compress -Depth 30 }

function Set-Inbox([string]$Archivo, [string]$Slug, [string]$Direccion, [string]$Principal) {
    $bytes = [IO.File]::ReadAllBytes($Archivo)
    $bom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    $texto = [IO.File]::ReadAllText($Archivo, [Text.Encoding]::UTF8)
    $viejo = Read-BuzonJson $Archivo

    $nuevo = [ordered]@{ board = $Slug; url = $Direccion; mainBranch = $Principal; blocked = @($viejo.inbox.blocked | Where-Object { $_ }) }
    if ($viejo.inbox -is [pscustomobject]) { foreach ($k in $viejo.inbox.PSObject.Properties) { if (-not $nuevo.Contains($k.Name)) { $nuevo[$k.Name] = $k.Value } } }
    $obj = '{ ' + (@($nuevo.Keys | ForEach-Object { "$(Json $_): $(Json $nuevo[$_])" }) -join ', ') + ' }'

    $sitio = Find-Inbox $texto
    if ($sitio) { $sale = $texto.Substring(0, $sitio.Inicio) + $obj + $texto.Substring($sitio.Inicio + $sitio.Largo) }
    else {
        $nl = if ($texto.Contains("`r`n")) { "`r`n" } else { "`n" }
        $sangria = if ($texto -match '\n([ \t]+)"') { $Matches[1] } else { '    ' }
        $a = $texto.IndexOf('{')
        if ($a -lt 0) { throw "$Archivo no es un objeto JSON" }
        $coma = if (@($viejo.PSObject.Properties).Count) { ',' } else { $nl }
        $sale = $texto.Substring(0, $a + 1) + "$nl$sangria`"inbox`": $obj$coma" + $texto.Substring($a + 1)
    }

    # Antes de escribir: se vuelve a interpretar y todo lo demas tiene que seguir igual.
    $comp = $sale | ConvertFrom-Json
    $claves = @($viejo.PSObject.Properties.Name | Where-Object { $_ -ne 'inbox' })
    $despues = @($comp.PSObject.Properties.Name | Where-Object { $_ -ne 'inbox' })
    if (($claves -join '|') -cne ($despues -join '|')) { throw 'no escribo: cambiarian las claves de project.json' }
    foreach ($k in $claves) { if ((Json $viejo.$k) -cne (Json $comp.$k)) { throw "no escribo: cambiaria la clave $k" } }
    $esperado = (Json ([pscustomobject]$nuevo)) | ConvertFrom-Json
    if ((Json $comp.inbox) -cne (Json $esperado)) { throw 'no escribo: inbox no quedaria como se pide' }
    [IO.File]::WriteAllText($Archivo, $sale, (New-Object Text.UTF8Encoding($bom)))
}

try {
    if ($Lista) {
        $reg = @(Get-Registro)
        if (-not $reg.Count) { Fin 'sin proyectos registrados en esta maquina' 0 }
        foreach ($r in $reg) {
            if (-not (Test-Path -LiteralPath $r)) { "AVISO $r`: ya no existe"; continue }
            try { $b = if (Test-Path -LiteralPath (Join-Path $r '.ds-game-dev\project.json')) { Get-Buzon -Proyecto $r } }
            catch { "AVISO $($_.Exception.Message)"; continue }
            if (-not $b -or -not $b.Board) { "AVISO $r`: no tiene inbox"; continue }
            "$($b.Titulo) | carpeta: $($b.Raiz) | rama principal: $($b.Base) | tablero: $($b.Board) | url: $($b.Url)"
        }
        exit 0
    }

    $b = Get-Buzon -Proyecto $Proyecto
    $donde = if ($Proyecto) { $Proyecto } else { (Get-Location).ProviderPath }
    if (-not $b) { Fin "SIN PROYECTO: no hay .ds-game-dev\project.json en $donde ni por encima" 2 }

    if ($Tablero -or $Url) {
        if ($Tablero -notmatch '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$') { Fin "NO  -Tablero tiene que ser el slug (GUID) del tablero: '$Tablero'" 1 }
        if ($Url -notmatch '^https://[^\s"\\]+$') { Fin "NO  -Url tiene que empezar por https://: '$Url'" 1 }
        $archivo = Join-Path $b.Raiz '.ds-game-dev\project.json'
        if (-not (Test-Path -LiteralPath $archivo)) { Fin "NO  la copia principal no tiene $archivo" 1 }
        $inbox = (Read-BuzonJson $archivo).inbox
        if ($inbox.board -and $inbox.board -ne $Tablero -and -not $Cambia) { Fin "NO  ya hay tablero ($($inbox.board)). Para sustituirlo, repite con -Cambia" 1 }
        if (-not $b.Git -and -not $IniciaGit) { Fin 'NO  el proyecto no tiene git. Repite con -IniciaGit (git init y primer commit de todo; respeta .gitignore)' 1 }

        $actual = ''
        if ($b.Git) { $actual = "$(Invoke-BuzonGit $b.Repo @('symbolic-ref', '--short', '-q', 'HEAD'))" }
        if (-not $Rama) {
            $dicha = "$($inbox.mainBranch)"
            if ($b.Git) {
                if ($dicha) { $null = Invoke-BuzonGit $b.Repo @('show-ref', '--verify', '--quiet', "refs/heads/$dicha") }
                $Rama = if ($dicha -and $LASTEXITCODE -eq 0) { $dicha } else { $actual }
            }
            else { $Rama = if ($dicha) { $dicha } else { 'main' } }
        }
        if (-not $Rama) { Fin 'NO  no se sabe la rama principal: repite con -Rama <rama>' 1 }

        $rel = '.ds-game-dev/project.json'
        $sucio = $b.Git -and "$(Invoke-BuzonGit $b.Raiz @('diff', 'HEAD', '--name-only', '--', $rel))"
        Set-Inbox $archivo $Tablero $Url $Rama
        Add-Registro $b.Raiz
        "escrito: $archivo"

        $ErrorActionPreference = 'Continue'
        $mensaje = "chore: buz$([char]0xF3)n del proyecto"
        if (-not $b.Git) {
            git -C $b.Raiz init -q -b $Rama; $mal = $LASTEXITCODE
            if (-not $mal) { git -C $b.Raiz add -A; $mal = $LASTEXITCODE }
            if (-not $mal) { git -C $b.Raiz commit -q -m $mensaje; $mal = $LASTEXITCODE }
        }
        else {
            if ($actual -ne $Rama) { "AVISO la copia principal esta en '$actual', no en '$Rama': el commit queda en '$actual'" }
            git -C $b.Raiz ls-files --error-unmatch -- $rel *> $null
            $mal = 0
            if ($LASTEXITCODE) { git -C $b.Raiz add -- $rel; $mal = $LASTEXITCODE }
            if (-not $mal) {
                if (-not (git -C $b.Raiz status --porcelain -- $rel)) { Fin 'sin cambios que guardar: ya estaba asi' 0 }
                if ($sucio) { "AVISO el commit incluye tambien otros cambios de project.json que no estaban guardados" }
                git -C $b.Raiz commit -q -m $mensaje --only -- $rel; $mal = $LASTEXITCODE
            }
        }
        if ($mal) { Fin 'AVISO el tablero queda escrito pero el commit fallo: mira git y guardalo' 1 }
        Fin "guardado: commit en '$(git -C $b.Raiz symbolic-ref --short -q HEAD)'" 0
    }

    "proyecto: $($b.Titulo)"
    "carpeta: $($b.Carpeta)"
    "rama principal: $($b.Base)"
    if (-not $b.Board) {
        'SIN TABLERO'
        "Crealo antes de nada: seccion 'Crear el tablero' de $PSScriptRoot\SKILL.md"
        exit 1
    }
    "tablero: $($b.Board)"
    "url: $($b.Url)"
    Add-Registro $b.Raiz
    exit 0
}
catch { Fin "ERROR $($_.Exception.Message)" 1 }
