[CmdletBinding()]
param(
    # Espera a que este proceso termine.
    [int]$ProcessId,
    # Espera a que este archivo exista.
    [string]$Path,
    # Espera a que este log contenga el patron (regex).
    [string]$LogPath,
    [string]$Pattern,
    # Obligatorio: plazo maximo en segundos.
    [Parameter(Mandatory)] [int]$TimeoutSeconds
)
# Comprueba cada 2 s; sale con 0 si se cumple la condicion y con 1 si vence el plazo.
# Sustituye a los bucles de sleep de los agentes.
$ErrorActionPreference = 'Stop'
if (-not $ProcessId -and -not $Path -and -not ($LogPath -and $Pattern)) {
    Write-Output 'WAIT_FOR=ERROR indica -ProcessId, -Path o -LogPath con -Pattern'
    exit 2
}
$sw = [Diagnostics.Stopwatch]::StartNew()
while ($true) {
    $why = $null
    if ($ProcessId -and -not (Get-Process -Id $ProcessId -ErrorAction SilentlyContinue)) { $why = "proceso $ProcessId terminado" }
    elseif ($Path -and (Test-Path -LiteralPath $Path)) { $why = "existe $Path" }
    elseif ($LogPath -and $Pattern -and (Test-Path -LiteralPath $LogPath)) {
        try {
            $fs = [IO.File]::Open($LogPath, 'Open', 'Read', 'ReadWrite, Delete')
            try { $text = (New-Object IO.StreamReader($fs)).ReadToEnd() } finally { $fs.Dispose() }
            if ($text -match $Pattern) { $why = "patron '$Pattern' en $LogPath" }
        } catch { }
    }
    if ($why) { Write-Output ("WAIT_FOR=OK {0} ({1:N0} s)" -f $why, $sw.Elapsed.TotalSeconds); exit 0 }
    if ($sw.Elapsed.TotalSeconds -ge $TimeoutSeconds) { Write-Output "WAIT_FOR=TIMEOUT tras $TimeoutSeconds s"; exit 1 }
    Start-Sleep -Milliseconds ([int][math]::Min(2000, [math]::Max(100, ($TimeoutSeconds - $sw.Elapsed.TotalSeconds) * 1000)))
}
