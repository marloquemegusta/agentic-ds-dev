# Arranque de un juego (ver references/arranque.md):
#   new-game.ps1 -ProjectPath <carpeta> -Title "<nombre>" [-Branch main] [-Story]   juego nuevo
#   new-game.ps1 -ProjectPath <carpeta> -Adopt [-Title "<nombre>"] [-Story]         proyecto que ya existe
#   new-game.ps1 -ProjectPath <carpeta> -Commit                                     primer guardado
# Nunca pisa archivos ni hace push. Lo que anade queda apuntado en .git/ds-new-game.txt.
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string]$ProjectPath,
    [string]$Title,
    [string]$Branch = 'main',
    [switch]$Story,
    [switch]$Adopt,
    [switch]$Commit
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'project-common.ps1')
$skillRoot = Split-Path -Parent $PSScriptRoot
$utf8 = New-Object System.Text.UTF8Encoding($false)
# Para que las rutas con tildes que devuelve git lleguen enteras.
try { [Console]::OutputEncoding = $utf8 } catch { }
$maxBytes = 50MB
# Los tests bajan el limite para no escribir archivos enormes.
if ($env:DS_NEW_GAME_MAX_MB) { $maxBytes = [long]$env:DS_NEW_GAME_MAX_MB * 1MB }
# Cierto solo mientras el .git recien creado por -Adopt no tiene el estado previo guardado.
$script:dropGit = $false
$root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ProjectPath).TrimEnd('\')

function Stop-NewGame([string]$Message) {
    $gitDir = Join-Path $root '.git'
    if ($script:dropGit -and (Test-Path -LiteralPath $gitDir)) {
        Remove-Item -LiteralPath $gitDir -Recurse -Force
        $Message += ' (no se ha guardado nada; se ha retirado el .git recien creado)'
    }
    Write-Output "DS_NEW_GAME=FAIL $Message"
    exit 1
}
trap { Stop-NewGame "error inesperado: $($_.Exception.Message)" }

# git escribe avisos en stderr; con 'Stop', PowerShell 5.1 los convertiria en error.
function Invoke-Git([string[]]$GitArgs) {
    $ErrorActionPreference = 'Continue'
    $out = & git -C $root -c core.quotepath=true -c core.safecrlf=false @GitArgs 2>$null
    $script:gitExit = $LASTEXITCODE
    return $out
}

# git escribe las rutas raras entre comillas y con escapes octales (ASCII puro): asi
# no depende de la codificacion de la consola, que con la salida en tuberia falla.
function ConvertFrom-GitPath([string]$Name) {
    if (-not $Name.StartsWith('"')) { return $Name }
    $bytes = New-Object System.Collections.Generic.List[byte]
    foreach ($m in [regex]::Matches($Name.Substring(1, $Name.Length - 2), '\\([0-7]{3})|\\(.)|([^\\])')) {
        if ($m.Groups[1].Success) { $bytes.Add([Convert]::ToByte($m.Groups[1].Value, 8)) }
        elseif ($m.Groups[2].Success) {
            $c = switch -CaseSensitive ($m.Groups[2].Value) { 't' { "`t" } 'n' { "`n" } default { $_ } }
            $bytes.AddRange($utf8.GetBytes([string]$c))
        } else { $bytes.AddRange($utf8.GetBytes($m.Groups[3].Value)) }
    }
    return $utf8.GetString($bytes.ToArray())
}

function Get-GitNames([string[]]$GitArgs) {
    return @(Invoke-Git (@('ls-files') + $GitArgs) | Where-Object { $_ } | ForEach-Object { ConvertFrom-GitPath $_ })
}

function Test-HasCommits {
    Invoke-Git @('rev-parse', '--verify', '-q', 'HEAD') | Out-Null
    return ($script:gitExit -eq 0)
}

function Get-GitPath([string]$Name) {
    $path = "$(Invoke-Git @('rev-parse', '--git-path', $Name))"
    if (-not [IO.Path]::IsPathRooted($path)) { $path = Join-Path $root $path }
    return $path
}

function Test-Identity {
    foreach ($pair in @(@('user.name', 'NAME'), @('user.email', 'EMAIL'))) {
        $fromEnv = [Environment]::GetEnvironmentVariable("GIT_AUTHOR_$($pair[1])") -and [Environment]::GetEnvironmentVariable("GIT_COMMITTER_$($pair[1])")
        if ($fromEnv) { continue }
        $ErrorActionPreference = 'Continue'
        # Desde el propio repositorio: includeIf "gitdir:..." cambia la identidad por carpeta.
        $value = & git -C $root config --get $pair[0] 2>$null
        if (-not $value) {
            Stop-NewGame "git no tiene identidad. Falta: git config --global $($pair[0]) `"<tu $($pair[1].ToLower())>`""
        }
    }
}

# Carpeta antecesora (sin contar la propia) que ya es un repositorio.
function Get-ParentRepo {
    $dir = Split-Path -Parent $root
    while ($dir) {
        if (Test-Path -LiteralPath (Join-Path $dir '.git')) { return $dir }
        $dir = Split-Path -Parent $dir
    }
    return $null
}

function Remove-Accents([string]$Text) {
    return [regex]::Replace($Text.Normalize([Text.NormalizationForm]::FormD), '\p{Mn}', '')
}

function Get-Slug([string]$Text) {
    $slug = ((Remove-Accents $Text).ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
    if ($slug.Length -gt 40) { $slug = $slug.Substring(0, 40).Trim('-') }
    if (-not $slug) { $slug = 'juego' }
    return $slug
}

# Nombre para una cadena de C: ASCII, una linea de consola y escapado.
function Get-CTitle([string]$Text) {
    $plain = (Remove-Accents $Text) -replace '[\u2018\u2019]', "'" -replace '[\u201C\u201D\u00AB\u00BB]', '"'
    $plain = (($plain -replace '[^\x20-\x7E]', '') -replace '\s+', ' ').Trim()
    if (-not $plain) { $plain = 'NDS Game' }
    if ($plain.Length -gt 31) { $plain = $plain.Substring(0, 31) }
    return $plain.Replace('\', '\\').Replace('"', '\"').Replace('?', '\?')
}

function Write-Lf([string]$Path, [string]$Text) {
    [IO.File]::WriteAllText($Path, ($Text -replace "`r`n", "`n"), $utf8)
}

function Get-RelativeName([string]$Path, [string]$Base) {
    return $Path.Substring($Base.Length).TrimStart('\').Replace('\', '/')
}

# Archivos del proyecto, sin git, worktrees, restos de compilar ni capturas de pruebas
# (artifacts/ llega a decenas de miles), y sin seguir junctions.
function Get-ProjectFiles([string]$Skip = '^(\.git|\.worktrees|\.ds-game-dev/build|artifacts)/') {
    if (-not (Test-Path -LiteralPath $root)) { return }
    $folders = New-Object System.Collections.Generic.Stack[string]
    $folders.Push($root)
    $script:links = @()
    while ($folders.Count) {
        foreach ($item in Get-ChildItem -LiteralPath $folders.Pop() -Force) {
            $rel = Get-RelativeName $item.FullName $root
            if (-not $item.PSIsContainer) {
                if ($rel -notmatch $Skip) { $item }
            } elseif ($item.LinkType -notin 'Junction', 'SymbolicLink' -and "$rel/" -notmatch $Skip) {
                $folders.Push($item.FullName)
            } elseif ($item.LinkType) { $script:links += $rel }
        }
    }
}

function Test-Secret([string]$Name) {
    $leaf = ($Name -split '/')[-1]
    if ($leaf -eq '.env.example') { return $false }
    if ($Name -match '(^|/)(\.claude/settings|\.ds-game-dev/ftp)\.local\.json$') { return $true }
    foreach ($pattern in '.env', '.env.*', '*.pem', '*.key', '*.p12', '*.pfx', 'id_rsa*', 'credentials*.json') {
        if ($leaf -like $pattern) { return $true }
    }
    return $false
}

# Deja fuera de git lo regenerable, lo de esta maquina y lo que parece secreto.
# Lo que ya esta en el historial no se toca.
function Protect-LocalFiles {
    $exclude = Get-GitPath 'info/exclude'
    $lines = @()
    $tracked = @(Get-GitNames @('--cached'))
    $own = [ordered]@{
        'artifacts/' = '^artifacts/'; '*.nds.*.json' = '\.nds\.\w+\.json$'; '.worktrees/' = '(^|/)\.worktrees/'; 'assets/inbox/' = '^assets/inbox/'
        '.claude/settings.local.json' = '^\.claude/settings\.local\.json$'
        '.ds-game-dev/build/' = '^\.ds-game-dev/build/'; '.ds-game-dev/ftp.local.json' = '^\.ds-game-dev/ftp\.local\.json$'
        '__pycache__/' = '(^|/)__pycache__/'; 'include/build_tag.h' = '^include/build_tag\.h$'
    }
    foreach ($line in $own.Keys) {
        if (-not ($tracked -match $own[$line])) { $lines += $line }
    }
    # git si sigue los enlaces a carpeta: guardaria contenido de fuera del proyecto.
    # Van antes de listar nada para que tampoco los recorra.
    Get-ProjectFiles '^(\.git|\.worktrees|\.ds-game-dev/build)/' | Out-Null
    foreach ($name in $script:links) {
        if ((Test-HasCommits) -and ($tracked | Where-Object { $_.StartsWith("$name/") })) { continue }
        Write-Output "DS_LINK $name (enlace a otra carpeta; no se guarda)"
        $lines += '/' + ($name -replace '([\\*?\[\]])', '\$1')
    }
    Add-MissingLines $exclude $lines
    $lines = @()
    $scope = @('--others', '--exclude-standard')
    if (-not (Test-HasCommits)) { $scope += '--cached' }
    foreach ($name in @(Get-GitNames $scope | Where-Object { Test-Secret $_ } | Select-Object -Unique)) {
        Write-Output "DS_SECRET $name (no se guarda)"
        $lines += '/' + ($name -replace '([\\*?\[\]])', '\$1')
    }
    Add-MissingLines $exclude $lines
}

# git add -A sin secretos ni enlaces a carpeta, aunque estuvieran ya preparados o un .gitignore los readmita.
function Add-Everything {
    Invoke-Git @('add', '-A') | Out-Null
    if ($script:gitExit -ne 0) { Stop-NewGame 'git add fallo' }
    if (Test-HasCommits) { return }
    $outside = {
        param($name)
        foreach ($link in $script:links) { if ($name -eq $link -or $name.StartsWith("$link/")) { return $true } }
        return $false
    }
    foreach ($name in @(Get-GitNames @('--cached') | Where-Object { (Test-Secret $_) -or (& $outside $_) })) {
        Invoke-Git @('rm', '--cached', '-f', '-q', '--', $name) | Out-Null
        if ($script:gitExit -ne 0) { Stop-NewGame "no se pudo retirar $name de lo preparado" }
    }
}

function Read-Record {
    $path = Get-GitPath 'ds-new-game.txt'
    $record = @{ mode = ''; files = @(); path = $path }
    if (Test-Path -LiteralPath $path) {
        foreach ($line in [IO.File]::ReadAllLines($path)) {
            if ($line -match '^# modo=(\w+)') { $record.mode = $Matches[1] }
            elseif ($line) { $record.files += $line }
        }
    }
    return $record
}

function Save-Record($Record) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Record.path) | Out-Null
    $lines = @("# modo=$($Record.mode)") + @($Record.files | Select-Object -Unique)
    Write-Lf $Record.path (($lines -join "`n") + "`n")
}

function Add-MissingLines([string]$Path, [string[]]$Wanted) {
    $text = if (Test-Path -LiteralPath $Path) { [IO.File]::ReadAllText($Path) } else { '' }
    $have = @($text -split "`r?`n")
    $missing = @($Wanted | Where-Object { $have -notcontains $_ })
    if (-not $missing.Count) { return }
    if ($text -and -not $text.EndsWith("`n")) { $text += "`n" }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path) | Out-Null
    Write-Lf $Path ($text + ($missing -join "`n") + "`n")
}

# Copia una carpeta de plantillas sin pisar nada, sustituyendo las marcas.
function Copy-Templates([string]$Source, [string]$Prefix, [hashtable]$Marks) {
    foreach ($file in Get-ChildItem -LiteralPath $Source -Recurse -File -Force) {
        $rel = $Prefix + (Get-RelativeName $file.FullName $Source)
        if ($rel -eq 'LORE.md' -and -not $Story) { continue }
        $target = Join-Path $root $rel
        if (Test-Path -LiteralPath $target) { continue }
        $text = [IO.File]::ReadAllText($file.FullName)
        foreach ($key in $Marks.Keys) {
            $value = $Marks[$key]
            if ($file.Extension -eq '.json') { $value = $value.Replace('\', '\\').Replace('"', '\"') }
            $text = $text.Replace("{{$key}}", $value)
        }
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
        Write-Lf $target $text
    }
}

function Save-Json([string]$Path, $Value) {
    Write-Lf $Path (($Value | ConvertTo-Json -Depth 10) + "`n")
}

function Test-BigFiles([string[]]$Names) {
    $big = @()
    # Con Git LFS instalado, lo que .gitattributes manda a LFS no cuenta.
    $hasLfs = [bool](Invoke-Git @('config', '--get', 'filter.lfs.clean'))
    foreach ($name in $Names) {
        $path = Join-Path $root $name
        if ((Test-Path -LiteralPath $path -PathType Leaf) -and (Get-Item -LiteralPath $path -Force).Length -gt $maxBytes) {
            if ($hasLfs -and "$(Invoke-Git @('check-attr', 'filter', '--', $name))" -match ': filter: lfs$') { continue }
            $big += "DS_BIG_FILE mb=$([int]((Get-Item -LiteralPath $path -Force).Length / 1MB)) $name"
        }
    }
    return $big
}

function Save-Commit([string]$Message, [string[]]$Paths) {
    $messageFile = [IO.Path]::GetTempFileName()
    try {
        Write-Lf $messageFile "$Message`n"
        $gitArgs = @('commit', '-q', '-F', $messageFile)
        if ($Paths) { $gitArgs += '--'; $gitArgs += $Paths }
        Invoke-Git $gitArgs | Out-Null
        if ($script:gitExit -ne 0) { Stop-NewGame "git commit fallo (codigo $($script:gitExit)); mira 'git status' en $root" }
    } finally { Remove-Item -LiteralPath $messageFile -Force -ErrorAction SilentlyContinue }
}

if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Stop-NewGame 'git no esta instalado o no esta en el PATH' }
if ($Adopt -and $Commit) { Stop-NewGame '-Adopt y -Commit son pasos distintos: primero -Adopt, luego -Commit' }
$hasGit = Test-Path -LiteralPath (Join-Path $root '.git')
if ($hasGit -and ($Adopt -or $Commit)) {
    Invoke-Git @('symbolic-ref', '-q', 'HEAD') | Out-Null
    if ($script:gitExit -eq 1) { Stop-NewGame 'HEAD desacoplado (no hay rama activa): cambia a una rama con git switch <rama> y repite' }
    if ($script:gitExit -ne 0) { Stop-NewGame "git no puede leer el repositorio de $root; mira 'git status'" }
}

# ---------------------------------------------------------------- guardar
if ($Commit) {
    if (-not $hasGit) { Stop-NewGame "no hay repositorio en $root; primero crea o adopta el proyecto" }
    $record = Read-Record
    if (-not $record.mode) { Stop-NewGame 'no hay registro de new-game (.git/ds-new-game.txt); primero crea o adopta el proyecto' }
    $everything = ($record.mode -eq 'nuevo') -and -not (Test-HasCommits)
    if (-not $everything -and -not $record.files.Count) {
        Write-Output "DS_NEW_GAME=NOTHING no queda nada de new-game por guardar"
        exit 0
    }
    & (Join-Path $PSScriptRoot 'check-docs.ps1') -ProjectPath $root
    if ($LASTEXITCODE -ne 0) { Stop-NewGame 'los documentos no pasan check-docs; arregla lo de arriba y repite' }
    Test-Identity
    $config = Get-DsProjectConfig $root
    if ($everything) {
        $rom = Get-DsRomPath $config $root
        if (-not (Test-Path -LiteralPath $rom)) { Stop-NewGame "falta la ROM $rom; compila con build-project.ps1 y pasa el smoke antes de guardar" }
        if (-not (Test-Path -LiteralPath (Get-DsBuildInfoPath $root $rom))) { Stop-NewGame 'falta el buildinfo de la ROM; compila con build-project.ps1' }
        Protect-LocalFiles
        $names = Get-GitNames @('--cached', '--others', '--exclude-standard')
        $names = @($names | Where-Object { -not (Test-Secret $_) })
    } else {
        $names = @()
        foreach ($name in $record.files) {
            if (-not (Test-Path -LiteralPath (Join-Path $root $name))) { continue }
            Invoke-Git @('check-ignore', '-q', '--', $name) | Out-Null
            if ($script:gitExit -eq 0) { Write-Output "DS_IGNORED $name (lo ignora git; no se guarda)"; continue }
            $names += $name
        }
    }
    $big = @(Test-BigFiles $names)
    if ($big.Count) { $big; Stop-NewGame 'hay archivos de mas de 50 MB: excluyelos o pasalos a Git LFS' }
    if ($everything) {
        Add-Everything
        $shownTitle = if ($Title) { $Title } else { "$($config.title)" }
        Save-Commit "Arranque de $shownTitle" @()
    } else {
        if ($names.Count) {
            Invoke-Git (@('add', '--') + $names) | Out-Null
            if ($script:gitExit -ne 0) { Stop-NewGame 'git add fallo' }
            Invoke-Git (@('diff', '--cached', '--quiet', '--') + $names) | Out-Null
        }
        if (-not $names.Count -or $script:gitExit -eq 0) {
            $record.files = @(); Save-Record $record
            Write-Output "DS_NEW_GAME=NOTHING no queda nada de new-game por guardar"
            exit 0
        }
        $message = if ($record.mode -eq 'nuevo') { 'Documentos anadidos de la plantilla' } else { 'Adopta la forma de trabajo comun: documentos y ayudantes' }
        Save-Commit $message $names
    }
    $record.files = @(); Save-Record $record
    Write-Output "DS_NEW_GAME=COMMITTED commit=$(Invoke-Git @('rev-parse', '--short=7', 'HEAD'))"
    exit 0
}

# ---------------------------------------------------------------- crear o adoptar
if ((Test-Path -LiteralPath $root) -and -not (Test-Path -LiteralPath $root -PathType Container)) { Stop-NewGame "$root no es una carpeta" }
$previousMode = if ($hasGit) { (Read-Record).mode } else { '' }
$parentRepo = Get-ParentRepo
$previous = @{}
$created = New-Object System.Collections.Generic.List[string]

if (-not $Adopt) {
    $rerun = ($previousMode -eq 'nuevo')
    if ($hasGit -and -not $rerun -and (Test-HasCommits)) { Stop-NewGame 'la carpeta ya tiene un repositorio con historial que no creo new-game; usa -Adopt' }
    if (-not $Title -and -not $rerun) { Stop-NewGame 'falta -Title "<nombre>" (para un proyecto que ya existe, usa -Adopt)' }
    if (-not $hasGit -and $parentRepo) { Stop-NewGame "la carpeta esta dentro de otro repositorio git ($parentRepo); elige otra" }
    if (-not $rerun -and (Test-Path -LiteralPath $root)) {
        $content = @(Get-ChildItem -LiteralPath $root -Force | Where-Object {
                $_.Name -ne '.git' -and ($_.PSIsContainer -or -not ($_.Name.StartsWith('.') -or ($_.Attributes -band [IO.FileAttributes]::Hidden))) })
        if ($content.Count) { Stop-NewGame "la carpeta ya tiene contenido ($($content[0].Name)); si es un proyecto que ya existe, usa -Adopt" }
    }
} else {
    if (-not (Test-Path -LiteralPath $root)) { Stop-NewGame "no existe $root" }
    if (-not $hasGit -and $parentRepo) { Stop-NewGame "la carpeta esta dentro de otro repositorio git ($parentRepo); adopta la raiz del repositorio" }
    $hasConfig = Test-Path -LiteralPath (Join-Path $root '.ds-game-dev\project.json')
    $code = @(Get-ProjectFiles | Where-Object { $_.Extension -in '.c', '.cpp', '.cc', '.h', '.hpp', '.s' })
    if (-not $hasConfig -and -not $code.Count) { Stop-NewGame 'no hay codigo ni .ds-game-dev/project.json que adoptar; para un juego nuevo, quita -Adopt' }
    foreach ($file in Get-ProjectFiles) { $previous[$file.FullName] = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash }
}

# Repositorio primero: si algo falla despues, la segunda pasada puede seguir.
if (-not $hasGit) {
    if ($Adopt) { $script:dropGit = $true }
    New-Item -ItemType Directory -Force -Path $root | Out-Null
    Invoke-Git @('init', '-q', '-b', $Branch) | Out-Null
    if ($script:gitExit -ne 0) { Stop-NewGame "git init fallo (rama '$Branch')" }
    # Sin conversion de finales de linea: lo guardado es byte a byte lo que hay.
    Invoke-Git @('config', 'core.autocrlf', 'false') | Out-Null
} elseif (-not $Adopt -and -not (Test-HasCommits) -and ($PSBoundParameters.ContainsKey('Branch') -or -not $previousMode)) {
    Invoke-Git @('symbolic-ref', 'HEAD', "refs/heads/$Branch") | Out-Null
    if ($script:gitExit -ne 0) { Stop-NewGame "nombre de rama no valido: $Branch" }
}
$currentBranch = "$(Invoke-Git @('symbolic-ref', '--short', '-q', 'HEAD'))"
if (-not $currentBranch) { $currentBranch = $Branch }

if ($Adopt) {
    # Sin commits (recien creado o un git init anterior) primero se guarda lo que habia.
    $snapshot = -not (Test-HasCommits)
    if ($snapshot) { Test-Identity }
    Protect-LocalFiles
    if ($snapshot) {
        $names = Get-GitNames @('--cached', '--others', '--exclude-standard')
        $big = @(Test-BigFiles @($names | Where-Object { -not (Test-Secret $_) }))
        if ($big.Count) {
            $big
            Stop-NewGame 'hay archivos de mas de 50 MB: ignoralos en .gitignore o preparalos con Git LFS y repite'
        }
        Add-Everything
        Save-Commit 'Estado previo a la adopcion' @()
        $script:dropGit = $false
    }
}

$record = Read-Record
if (-not $record.mode) { $record.mode = if ($Adopt) { 'adopcion' } else { 'nuevo' } }
Save-Record $record
$before = @{}
foreach ($file in Get-ProjectFiles) { $before[$file.FullName] = $true }

$configPath = Join-Path $root '.ds-game-dev\project.json'
if (-not $Title -and (Test-Path -LiteralPath $configPath)) { $Title = "$((Get-DsProjectConfig $root).title)" }
if (-not $Title) { $Title = Split-Path -Leaf $root }

if (-not $Adopt) {
    # Con historial el juego ya ha crecido: no se le vuelve a echar el codigo de ejemplo.
    if (-not (Test-HasCommits)) {
        $newConfig = -not (Test-Path -LiteralPath $configPath)
        & (Join-Path $PSScriptRoot 'scaffold-project.ps1') -ProjectPath $root -Title $Title | Out-Null
        if ($newConfig) {
            $config = Get-DsProjectConfig $root
            $config.romUploadName = "$(Get-Slug $Title).nds"
            $config | Add-Member -Force -NotePropertyName bootCheck -NotePropertyValue ([pscustomobject]@{ scenario = 'scenarios/smoke.json' })
            # La orden se lanza desde la carpeta del juego; $HOME vale en PowerShell y en Bash.
            $config | Add-Member -Force -NotePropertyName bootReceipt -NotePropertyValue ([pscustomobject]@{
                    command = 'powershell -NonInteractive -ExecutionPolicy Bypass -File "$HOME/.claude/skills/ds-game-dev/scripts/boot-receipt.ps1" -ProjectPath . -RomPath'
                    scenarios = [pscustomobject]@{ default = 'scenarios/smoke.json' } })
            if ($config.inbox -and $config.inbox.PSObject.Properties['mainBranch']) { $config.inbox.mainBranch = $currentBranch }
            Save-Json $configPath $config
        }
        Add-MissingLines (Join-Path $root '.gitignore') @([IO.File]::ReadAllLines((Join-Path $skillRoot 'templates\project\.gitignore')) | Where-Object { $_ })
        # Los archivos de texto de la plantilla, siempre en LF.
        foreach ($file in Get-ProjectFiles) {
            if ($before[$file.FullName]) { continue }
            if ([Array]::IndexOf([IO.File]::ReadAllBytes($file.FullName), [byte]0) -ge 0) { continue }
            Write-Lf $file.FullName ([IO.File]::ReadAllText($file.FullName))
        }
        $mainPath = Join-Path $root 'source\main.c'
        if (Test-Path -LiteralPath $mainPath) {
            $main = [IO.File]::ReadAllText($mainPath)
            $marker = '#define GAME_TITLE "NDS Game" /* DS_GAME_TITLE */'
            if ($main.Contains($marker)) {
                Write-Lf $mainPath $main.Replace($marker, "#define GAME_TITLE `"$(Get-CTitle $Title)`" /* DS_GAME_TITLE */")
            }
        }
    }
} elseif (-not (Test-Path -LiteralPath $configPath)) {
    $roms = @(Get-ProjectFiles '^(\.git|\.worktrees|\.ds-game-dev|artifacts)/' | Where-Object { $_.Extension -eq '.nds' })
    $copy = @()
    foreach ($dir in 'source', 'include') {
        if (Test-Path -LiteralPath (Join-Path $root $dir) -PathType Container) { $copy += [ordered]@{ source = $dir; destination = "arm9/$dir" } }
    }
    $config = [ordered]@{
        title = $Title
        rom = $(if ($roms.Count -eq 1) { Get-RelativeName $roms[0].FullName $root } else { 'game.nds' })
        outputRom = 'game-blocksds.nds'
        buildTemplate = 'skill-default'
        blocksdsImage = 'skylyrac/blocksds:slim-latest'
        copy = @($copy)
        hostTests = @()
        scenarioDirectory = 'scenarios'
        romUploadName = "$(Get-Slug $Title).nds"
        inbox = [ordered]@{ board = ''; url = ''; mainBranch = $currentBranch; blocked = @() }
    }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $configPath) | Out-Null
    Save-Json $configPath $config
    Write-Output 'DS_WARN project.json creado con valores supuestos: revisa rom, outputRom, buildTemplate y copy antes de compilar.'
}

$marks = @{ TITULO = $Title; RAMA = $currentBranch; FECHA = (Get-Date).ToString('yyyy-MM-dd') }
# Lo que las plantillas afirman del juego solo es cierto si el codigo es el de la plantilla.
if ($Adopt) {
    $marks.ENCENDIDO = 'PENDIENTE: qué escenario comprueba que la ROM enciende y responde.'
    $marks.ARCHIVOS = '| PENDIENTE: leído en el código | |'
    $marks.BANCOS = '| PENDIENTE: leído en el código | |'
    $marks.HOY = 'PENDIENTE: lo que hay jugable, leído en el código.'
    $marks.NOEXISTE = 'PENDIENTE: lo que se podría dar por hecho y no está, comprobado en el código.'
    $marks.ESTADO = 'Proyecto adoptado. Siguiente paso: PENDIENTE: revisar lo deducido y elegir el primer encargo.'
    $marks.ENTREGA = 'Adopción.** Repositorio, documentos y ayudantes sobre el juego que ya había.'
} else {
    $marks.ENCENDIDO = '`scenarios/smoke.json`: la ROM enciende y responde a un botón y al lápiz.'
    $marks.ARCHIVOS = @(
        '| `source/main.c` | Arranque, botones, lápiz y texto en las dos pantallas |'
        '| `source/logic.c`, `include/logic.h` | Lógica pura de ejemplo, con su test en `tests/c/` |'
        '| `include/ds_log.h` | Mensajes de depuración que recoge el emulador |') -join "`n"
    $marks.BANCOS = "| A | Texto de la pantalla de arriba |`n| C | Texto de la pantalla táctil |"
    $marks.HOY = '- La ROM enciende, enseña el nombre del juego y responde a A y al lápiz (`source/main.c`).'
    $marks.NOEXISTE = 'Todo lo que cuenta `DESIGN.md`: todavía no hay juego.'
    $marks.ESTADO = 'Proyecto recién creado: enciende y no tiene juego todavía. Siguiente paso: PENDIENTE: primera mecánica jugable.'
    $marks.ENTREGA = 'Arranque.** Proyecto, documentos y primera ROM que enciende.'
}
Copy-Templates (Join-Path $skillRoot 'templates\docs') '' $marks
Copy-Templates (Join-Path $skillRoot 'templates\claude') '.claude/' $marks

foreach ($file in Get-ProjectFiles) {
    if (-not $before[$file.FullName]) { $created.Add((Get-RelativeName $file.FullName $root)) }
}
$record.files = @($record.files) + @($created)
Save-Record $record

if ($Adopt) {
    $changed = @($previous.Keys | Where-Object {
            -not (Test-Path -LiteralPath $_) -or (Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash -ne $previous[$_] })
    Write-Output "DS_ADOPT previos=$($previous.Count) cambiados=$($changed.Count)"
    if ($changed.Count) { $changed; Stop-NewGame 'han cambiado archivos que ya existian; revisalos antes de seguir' }
}
Write-Output "DS_NEW_GAME=READY project=$root creados=$($created.Count)"
if ($Adopt) {
    Write-Output 'NEXT=Escribir los documentos leyendo el codigo, guardar con new-game.ps1 -Commit y comprobar que enciende en una copia de trabajo (references/arranque.md).'
} else {
    Write-Output 'NEXT=Rellenar los documentos, compilar (build-project.ps1), pasar scenarios/smoke.json mirando la captura y guardar con new-game.ps1 -Commit.'
}
exit 0
