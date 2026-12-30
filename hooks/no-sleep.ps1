# Hook PreToolUse de los subagentes (Bash/PowerShell): bloquea esperas ciegas.
# Bloquea `sleep N` / `Start-Sleep N` con N > 30 s y cualquier bucle que contenga sleep.
# Sale con 2 (bloquea) y explica por stderr como esperar con condicion.
$raw = [Console]::In.ReadToEnd()
try { $cmd = ($raw | ConvertFrom-Json).tool_input.command } catch { exit 0 }
if (-not $cmd) { exit 0 }
$why = $null
# Bucle de bash (for/while/until ...; do ... sleep ... done) o de PowerShell (for/foreach/while (...) { ... Start-Sleep ... })
if ($cmd -match '(?i)\b(for|while|until)\b[^;\n]*[;\n]\s*do\b[\s\S]*?\bsleep\b[\s\S]*?\bdone\b' -or
    $cmd -match '(?i)\b(for|foreach|while|do)\s*(\([^)]*\))?\s*\{[^}]*\bStart-Sleep\b') { $why = 'bucle con sleep' }
foreach ($m in [regex]::Matches($cmd, '(?i)\b(?:sleep|Start-Sleep(?:\s+-(?:Seconds|s))?)\s+(\d+)')) {
    if ([int]$m.Groups[1].Value -gt 30) { $why = "sleep de $($m.Groups[1].Value) s" }
}
if ($why) {
    [Console]::Error.WriteLine("Bloqueado ($why): no esperes a ciegas. Espera con condicion: powershell -File <skill ds-game-dev>/scripts/wait-for.ps1 -ProcessId/-Path/-LogPath+-Pattern -TimeoutSeconds N, o run_in_background y sigue con otra cosa. No termines tu turno con trabajo en segundo plano.")
    exit 2
}
exit 0
