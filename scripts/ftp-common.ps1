# Shared FTP settings for upload-rom.ps1 and fetch-device-log.ps1 (dot-sourced).
# No default host: with none saved, upload-rom.ps1 scans the local network and remembers it.
#
# Precedence, lowest to highest:
#   built-in defaults < skill config/ftp.json < skill config/ftp.local.json
#   (gitignored; IP aprendida por escaneo, compartida por todos los proyectos)
#   < project .ds-game-dev/project.json (romUploadName) < project
#   .ds-game-dev/ftp.local.json (gitignored) < explicit script parameters.

function Get-DsFtpSettings {
    param(
        [Parameter(Mandatory)] [string]$ProjectPath,
        [hashtable]$Overrides = @{}
    )
    $settings = [ordered]@{
        host = ''; port = 5000; remoteDirectory = '/roms/nds'
        remoteName = 'game.nds'; user = 'anonymous'; password = ''
    }
    $sources = @(
        @{ path = (Join-Path $PSScriptRoot '..\config\ftp.json'); map = $null },
        @{ path = (Join-Path $PSScriptRoot '..\config\ftp.local.json'); map = $null },
        @{ path = (Join-Path $ProjectPath '.ds-game-dev\project.json'); map = @{ romUploadName = 'remoteName' } },
        @{ path = (Join-Path $ProjectPath '.ds-game-dev\ftp.local.json'); map = $null }
    )
    foreach ($source in $sources) {
        if (-not (Test-Path -LiteralPath $source.path)) { continue }
        $json = Get-Content -Raw -Encoding UTF8 -LiteralPath $source.path | ConvertFrom-Json
        foreach ($prop in $json.PSObject.Properties) {
            $key = $prop.Name
            if ($source.map) {
                if (-not $source.map.ContainsKey($key)) { continue }
                $key = $source.map[$key]
            }
            if ($settings.Contains($key) -and $null -ne $prop.Value -and "$($prop.Value)" -ne '') { $settings[$key] = $prop.Value }
        }
    }
    foreach ($key in $Overrides.Keys) { $settings[$key] = $Overrides[$key] }
    $settings.port = [int]$settings.port
    return $settings
}

function Assert-DsFtpReachable {
    param([Parameter(Mandatory)] $Settings, [int]$TimeoutMs = 3000)
    # An empty name would resolve to this very PC.
    if ([string]::IsNullOrWhiteSpace("$($Settings.host)")) { throw "FTP_UNREACHABLE host= port=$($Settings.port). No hay IP de la DS guardada: pasa -HostName o sube con upload-rom.ps1, que la busca en la red." }
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $pending = $client.BeginConnect($Settings.host, $Settings.port, $null, $null)
        $ok = $pending.AsyncWaitHandle.WaitOne($TimeoutMs) -and $client.Connected
    } catch { $ok = $false } finally { $client.Close() }
    if (-not $ok) {
        throw "FTP_UNREACHABLE host=$($Settings.host) port=$($Settings.port). La DS no escucha en ese puerto: pide al usuario que abra ftpd.nds en la consola (y que esté en la misma red). No reintentes sin su aviso."
    }
}

function Get-DsFtpBase {
    param([Parameter(Mandatory)] $Settings)
    return "ftp://$($Settings.host):$($Settings.port)"
}

# Subredes /24 de las IPv4 locales (no loopback ni link-local): @{ ip; prefix }.
function Get-DsLocalSubnets {
    $list = @()
    foreach ($nic in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ($nic.OperationalStatus -ne 'Up' -or $nic.NetworkInterfaceType -eq 'Loopback') { continue }
        # Solo redes con puerta de enlace (la wifi o el cable de casa): fuera las virtuales de WSL, Docker o Hyper-V.
        if (-not ($nic.GetIPProperties().GatewayAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' -and $_.Address.ToString() -ne '0.0.0.0' })) { continue }
        foreach ($ua in $nic.GetIPProperties().UnicastAddresses) {
            if ($ua.Address.AddressFamily -ne 'InterNetwork') { continue }
            $ip = $ua.Address.ToString()
            if ($ip.StartsWith('127.') -or $ip.StartsWith('169.254.')) { continue }
            $list += [pscustomobject]@{ ip = $ip; prefix = ($ip.Split('.')[0..2] -join '.') }
        }
    }
    return @($list | Sort-Object prefix -Unique)
}

# Escanea el puerto FTP en la /24 de cada IPv4 local, en paralelo y con un tope total.
# Devuelve las IPs que responden (sin las propias).
function Find-DsFtpHost {
    param([Parameter(Mandatory)] [int]$Port, [int]$TimeoutMs = 8000)
    $subnets = Get-DsLocalSubnets
    $own = @($subnets | ForEach-Object { $_.ip })
    $probes = @()
    foreach ($sn in $subnets) {
        foreach ($i in 1..254) {
            $ip = "$($sn.prefix).$i"
            if ($own -contains $ip) { continue }
            $c = New-Object System.Net.Sockets.TcpClient
            try { $probes += [pscustomobject]@{ ip = $ip; client = $c; task = $c.ConnectAsync($ip, $Port) } } catch { $c.Close() }
        }
    }
    $deadline = [DateTime]::UtcNow.AddMilliseconds($TimeoutMs)
    while ([DateTime]::UtcNow -lt $deadline -and @($probes | Where-Object { -not $_.task.IsCompleted }).Count -gt 0) { Start-Sleep -Milliseconds 100 }
    $open = @($probes | Where-Object { $_.task.IsCompleted -and -not $_.task.IsFaulted -and -not $_.task.IsCanceled -and $_.client.Connected })
    # Un puerto abierto no basta (NAS, impresoras...): el servidor FTP saluda con "220 ...".
    $found = @()
    foreach ($pr in $open) {
        try {
            $stream = $pr.client.GetStream()
            $buf = New-Object byte[] 64
            $rd = $stream.ReadAsync($buf, 0, 64)
            if ($rd.Wait(1500) -and $rd.Result -ge 3 -and [Text.Encoding]::ASCII.GetString($buf, 0, 3) -eq '220') { $found += $pr.ip }
        } catch { }
    }
    foreach ($pr in $probes) { try { $pr.client.Close() } catch {} }
    return $found
}

# Guarda la IP aprendida en config/ftp.local.json (estado de la maquina, no versionado).
function Save-DsLearnedHost {
    param([Parameter(Mandatory)] [string]$HostName)
    $path = Join-Path $PSScriptRoot '..\config\ftp.local.json'
    $obj = [ordered]@{}
    if (Test-Path -LiteralPath $path) {
        try { foreach ($prop in (Get-Content -Raw -Encoding UTF8 -LiteralPath $path | ConvertFrom-Json).PSObject.Properties) { $obj[$prop.Name] = $prop.Value } } catch { }
    }
    $obj['host'] = $HostName
    [IO.File]::WriteAllText($path, (($obj | ConvertTo-Json) + "`n"), (New-Object Text.UTF8Encoding($false)))
}
