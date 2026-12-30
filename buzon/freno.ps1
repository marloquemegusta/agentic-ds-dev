# Hook PreToolUse de la skill buzon: el buzon recibe, reparte y mira; no hace la obra.
# Sale con 2 (bloquea) y explica que hacer. Se levanta solo si el ULTIMO mensaje escrito por el usuario
# dice "hazlo tu aqui": se lee de la transcripcion, asi que el modelo no puede levantarlo.
$ErrorActionPreference = 'SilentlyContinue'
$sr = New-Object IO.StreamReader([Console]::OpenStandardInput(), [Text.Encoding]::UTF8)
try { $j = $sr.ReadToEnd() | ConvertFrom-Json } catch { exit 0 }
if ($j.agent_id) { exit 0 }   # un ayudante ya permitido (lector...) trabaja con sus propias reglas
$t = "$($j.tool_name)"; $i = $j.tool_input; $why = $null

if ($t -eq 'Agent' -or $t -eq 'Task') {
    $ok = 'lector', 'cierre', 'Explore', 'web-fetch', 'claude-code-guide', 'relevo'
    if ($ok -notcontains "$($i.subagent_type)") { $why = "lanzar el ayudante '$($i.subagent_type)'" }
}
elseif ($t -eq 'Edit' -or $t -eq 'Write' -or $t -eq 'NotebookEdit') {
    $p = "$($i.file_path)$($i.notebook_path)" -replace '/', '\'
    if ($p) {
        if ($p -notmatch '^([A-Za-z]:|\\\\)') { $p = Join-Path "$($j.cwd)" $p }
        $p = [IO.Path]::GetFullPath($p)
        $memoria = [IO.Path]::GetFullPath((Join-Path $HOME '.claude\projects')) + '\'
        if (-not $p.StartsWith($memoria, [StringComparison]::OrdinalIgnoreCase)) {
            # Es obra si algun antecesor es un proyecto DS o un repo; la carpeta notas\ de su raiz se permite.
            $d = [IO.Path]::GetDirectoryName($p)
            while ($d) {
                if ([IO.File]::Exists([IO.Path]::Combine($d, '.ds-game-dev\project.json')) -or [IO.Directory]::Exists([IO.Path]::Combine($d, '.git')) -or [IO.File]::Exists([IO.Path]::Combine($d, '.git'))) {
                    if ($p.StartsWith($d.TrimEnd('\') + '\notas\', [StringComparison]::OrdinalIgnoreCase)) { $why = $null; break }
                    $why = "editar $p"; break   # manda el proyecto o repo mas cercano al archivo
                }
                $d = [IO.Path]::GetDirectoryName($d)
            }
        }
    }
}
elseif ($t -eq 'Bash' -or $t -eq 'PowerShell') {
    $c = "$($i.command)"
    # Scripts de compilar, probar y subir de la skill DS, mas inbox.blocked del proyecto de cwd.
    $nombres = @('build-project', 'build-partial-rom', 'build-docker', 'build-runtime', 'run-scenarios?', 'run-host-tests', 'boot-receipt', 'upload-rom')
    $d = "$($j.cwd)"
    while ($d) {
        $pj = [IO.Path]::Combine($d, '.ds-game-dev\project.json')
        if ([IO.File]::Exists($pj)) {
            try { $inbox = ([IO.File]::ReadAllText($pj, [Text.Encoding]::UTF8) | ConvertFrom-Json).inbox } catch { $inbox = $null }
            if ($inbox) { $nombres += @($inbox.blocked | Where-Object { $_ } | ForEach-Object { [regex]::Escape("$_") }); break }
        }
        try { $d = [IO.Path]::GetDirectoryName($d) } catch { break }
    }
    $n = $nombres -join '|'
    # Solo cuenta si se EJECUTA: al empezar una orden, tras -File, & o un interprete. Nombrarlo no.
    $ini = '(?:^|[;|&({\n`]|(?<![\w-])-file(?=[\s"''])|\b(?:then|do|else)\s|(?:^|[;&\n])[ \t]*(?:if|elif|while)\s+(?:!\s+)?|(?:^|[;|&({\n])[ \t]*\.(?=\s)' +
        '|\b(?:bash|sh|powershell|pwsh)(?:\.exe)?\b[^;|&\n]*?\s-(?:c|lc|command)\s+["'']|\bcmd(?:\.exe)?\s+//?c\s+["'']?)[ \t]*' +
        '(?:(?:\$[\w:]+\s*=|\w+=(?:"[^"\n]*"|''[^''\n]*''|\S*)|timeout\s+\S+|time|nohup|env|sudo|command|exec|xargs(?:\s+-\S+)*)\s+)*'
    # Delante de un programa: su ruta, con o sin comillas (entre comillas puede llevar espacios).
    $dir = '(?:"(?:[^"\n]*[\\/])?|''(?:[^''\n]*[\\/])?|(?:[^\s"'';|&()]*[\\/])?)'
    $fin = '(?=[\s;|&)}<>"''`]|$)'
    $shell = '(?:(?:[^\s"'';|&()]*[\\/])?(?:powershell|pwsh)(?:\.exe)?(?:\s+-(?:ExecutionPolicy|ep|ex|WindowStyle|w)\s+\S+|\s+-(?!(?:file|command|c)\s)\w+)*\s+)?'
    $py = '(?:(?:"[^"\n]*[\\/]|''[^''\n]*[\\/]|[^\s"'';|&()]*[\\/])?(?:python3?|py|node|bash|sh)(?:\.exe)?["'']?(?:\s+-(?:[XW]\s+[^\s"'']+|(?![cm]\b)[^\s"'']+))*\s+)?'
    $ruta = '(?:"(?:[^"\n]*[\\/])?(?:NOMBRES)[^"\\/\n]*\.(?:ps1|py|sh|bat|cmd|[cm]?js)\b|''(?:[^''\n]*[\\/])?(?:NOMBRES)[^''\\/\n]*\.(?:ps1|py|sh|bat|cmd|[cm]?js)\b|(?:[^\s"'';|&()<>]*[\\/])?(?:NOMBRES)[^\s"'';|&()\\/]*\.(?:ps1|py|sh|bat|cmd|[cm]?js)\b)'
    $obra = "(?i)$ini$shell$py$($ruta.Replace('NOMBRES', $n))",
            "(?i)$ini$dir(?:(?:make|cargo|blender)(?:\.exe)?[`"']?$fin|docker(?:\.exe)?[`"']?\s+(?:run|exec)$fin)",
            "(?i)$ini${dir}git(?:\.exe)?[`"']?(?:\s+(?:-C\s+(?:`"[^`"\n]+`"|'[^'\n]+'|\S+)|-c\s+(?:\w[\w.-]*=(?:`"[^`"\n]*`"|'[^'\n]*')|\S+)|--\S+))*\s+(?:merge|commit|push|pull|revert|am|apply|rebase|cherry-pick|reset|checkout|switch|restore|clean|stash(?!\s+(?:list|show)\b)|worktree\s+remove|branch\s+-[dD])$fin"
    # Un separador entre comillas es texto (rg "a|git push"), salvo en la orden de -c, -Command o cmd /c.
    $e = if ($t -eq 'Bash') { '\\' } else { '`' }
    $visto = [regex]::Replace($c, "`"(?:$e.|[^`"$e`n])*`"|'[^'`n]*'", [Text.RegularExpressions.MatchEvaluator] {
        param($q)
        if ($c.Substring(0, $q.Index) -match '(?i)(\s-(c|lc|command)|\bcmd(\.exe)?\s+//?c)\s+$') { return $q.Value }
        $q.Value -replace '(?<!\$)\(|[;|&{]', '_' })
    foreach ($r in $obra) { if ($visto -match $r) { $why = "ejecutar '$($Matches[0].Trim())'"; break } }
}
if (-not $why) { exit 0 }

if ($j.transcript_path -and (Test-Path -LiteralPath $j.transcript_path)) {
    # Get-Content -Tail se atasca con lineas de varios MB (imagenes pegadas): se lee el final de una vez.
    $f = [IO.File]::Open($j.transcript_path, 'Open', 'Read', 'ReadWrite'); $u = $null
    try { $n = [int][Math]::Min($f.Length, 64MB); [void]$f.Seek(-$n, 'End'); $r = New-Object IO.StreamReader($f, [Text.Encoding]::UTF8); $tx = $r.ReadToEnd() } finally { $f.Close() }
    # Hacia atras hasta un mensaje de verdad del usuario: la marca tambien sale en otras lineas.
    $marca = '"origin":{"kind":"human"'; $desde = $tx.Length - 1
    Add-Type -AssemblyName System.Web.Extensions; $s = New-Object Web.Script.Serialization.JavaScriptSerializer; $s.MaxJsonLength = [int]::MaxValue
    for ($vuelta = 0; $vuelta -lt 1000 -and $desde -ge 0; $vuelta++) {
        $k = $tx.LastIndexOf($marca, $desde, [StringComparison]::Ordinal)
        if ($k -lt 0) { break }
        $a = $tx.LastIndexOf([char]10, $k) + 1; $b = $tx.IndexOf([char]10, $k); if ($b -lt 0) { $b = $tx.Length }
        $o = $null; try { $o = $s.DeserializeObject($tx.Substring($a, $b - $a)) } catch {}
        if ($o -and -not $o['isMeta'] -and $o['type'] -ceq 'user' -and $o['origin'] -and $o['origin']['kind'] -ceq 'human') { $u = $o; $m = $o['message']['content']; break }
        # Lo que el usuario escribe mientras Claude trabaja se guarda como orden en cola.
        $q = if ($o -and $o['type'] -ceq 'attachment') { $o['attachment'] }
        if ($q -and $q['type'] -ceq 'queued_command' -and $q['origin'] -and $q['origin']['kind'] -ceq 'human') { $u = $o; $m = $q['prompt']; break }
        $desde = $a - 1
    }
    if ($u) {
        $x = if ($m -is [string]) { $m } else { ($m | Where-Object { $_['type'] -eq 'text' } | ForEach-Object { $_['text'] }) -join ' ' }
        # La negacion solo cuenta pegada a "aqui": "hazlo tu aqui, no lo hagas en una hija" levanta.
        if ($x -match '(?i)\bhazlo\s+t.\s+aqu.' -and $x -notmatch '(?i)\bno\s+(lo\s+)?ha(zlo|gas)\s+(t.\s+)?aqu.') { exit 0 }
    }
}
[Console]::Error.WriteLine("Buzon: no puedes $why desde aqui. Haz la ficha en el tablero y abre una hija (SKILL.md, 'Abrir una hija'). No busques otra forma de hacerlo; si el usuario quiere que lo hagas tu, tiene que escribir 'hazlo tu aqui'.")
exit 2
