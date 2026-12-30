# Vigila el disco. Sin opciones solo informa; con -Limpia borra SOLO lo que se regenera solo.
#   disco.ps1                      informe del proyecto de la carpeta actual y de la maquina
#   disco.ps1 -Proyecto <ruta>     lo mismo para otro proyecto
#   disco.ps1 -Todos               todos los proyectos registrados; la parte de la maquina, una vez
#   disco.ps1 -SoloProyecto        sin temporales, Docker ni LIBRE
#   disco.ps1 -Limpia              borra lo marcado AUTO
#   disco.ps1 -Copia <ruta>        informe de una copia de trabajo: que hay en ella que git no protege
# AUTO: compilacion Rust (target con CACHEDIR.TAG) y .ds-game-dev\build sin tocar en 24 h;
# contenedores y volumenes Docker de copias que no existen.
# MIRAR: todo lo demas. Lo que no este en git puede ser un original: se decide mirando, nunca por tamano.
param([switch]$Limpia, [string]$Copia, [int]$DiasTemporal = 7, [string]$Proyecto, [switch]$Todos, [switch]$SoloProyecto)
$ErrorActionPreference = 'SilentlyContinue'
. "$PSScriptRoot\comun.ps1"
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch {}
$reloj = [Diagnostics.Stopwatch]::StartNew()
# Recorre sin seguir enlaces (una carpeta enlazada puede apuntar a los originales) y aguanta rutas largas.
Add-Type -TypeDefinition @"
using System; using System.IO; using System.Collections.Generic; using System.Threading.Tasks;
public class Medida { public string Ruta; public double GB; public long N; public int Enlaces; public bool Fallo; public DateTime Ultimo; }
public static class Disco {
  static string Larga(string p) { return p.StartsWith(@"\\?\") ? p : @"\\?\" + p; }
  static bool EsEnlace(FileSystemInfo e) { return (e.Attributes & FileAttributes.ReparsePoint) != 0; }
  // Carpetas target\ con CACHEDIR.TAG hasta cuatro niveles por debajo, sin atravesar enlaces.
  public static string[] Targets(string raiz) { var r = new List<string>(); Busca(new DirectoryInfo(Larga(raiz)), 1, r); return r.ToArray(); }
  static void Busca(DirectoryInfo d, int nivel, List<string> r) { try { if (EsEnlace(d)) return; foreach (var h in d.GetDirectories()) { if (EsEnlace(h)) continue;
        if (string.Equals(h.Name, "target", StringComparison.OrdinalIgnoreCase) && File.Exists(h.FullName + @"\CACHEDIR.TAG")) r.Add(h.FullName.Substring(4));
        else if (nivel < 4) Busca(h, nivel + 1, r); } } catch { } }
  public static Medida Mide(string p) { var m = new Medida { Ruta = p }; long b = 0; var q = new Stack<string>();
    try { if (EsEnlace(new DirectoryInfo(Larga(p)))) { if (Directory.Exists(Larga(p))) { m.Enlaces = 1; return m; } } } catch { m.Fallo = true; return m; }
    q.Push(Larga(p));
    while (q.Count > 0) { try { foreach (var e in new DirectoryInfo(q.Pop()).EnumerateFileSystemInfos()) {
        if (EsEnlace(e)) { m.Enlaces++; continue; }
        var f = e as FileInfo; if (f == null) { q.Push(e.FullName); continue; }
        b += f.Length; m.N++; if (f.LastWriteTime > m.Ultimo) m.Ultimo = f.LastWriteTime; } } catch { m.Fallo = true; } }
    m.GB = b / 1073741824.0; return m; }
  public static Medida[] Varias(string[] ps) { var r = new Medida[ps.Length]; Parallel.For(0, ps.Length, new ParallelOptions { MaxDegreeOfParallelism = 6 }, i => r[i] = Mide(ps[i])); return r; }
}
"@
function Mide([string]$p) { [Disco]::Mide([IO.Path]::GetFullPath(($p -replace '/', '\')).TrimEnd('\')) }
function Es-Enlace([string]$p) { while ($p) { $i = Get-Item -LiteralPath $p -Force; if (-not $i -or ($i.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return $true }; $p = Split-Path $p -Parent }; $false }
# Hay un enlace entre una carpeta y algo que cuelga de ella (el incluido).
function Enlace-Bajo([string]$base, [string]$p) { while ($p.Length -gt $base.Length) { $i = Get-Item -LiteralPath $p -Force; if ($i -and ($i.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return $true }; $p = Split-Path $p -Parent }; $false }
# Solo se borra lo medido entero y sin enlaces dentro.
function Borra($m) { if ($m.Fallo -or $m.Enlaces -or (Es-Enlace $m.Ruta)) { "SALTADO $($m.Ruta): no se pudo leer entero o contiene enlaces"; return }; try { [IO.Directory]::Delete("\\?\$($m.Ruta)", $true) } catch {}; if (Test-Path -LiteralPath $m.Ruta) { "NO SE PUDO $($m.Ruta): en uso" } }
function Linea($k, $gb, $p, $x) { '{0,-6}{1,7:N1} GB  {2}  {3}' -f $k, $gb, $p, $x }

if ($Copia) {
    # La ruta se resuelve una sola vez: relativa o con corchetes, todo sale de aqui.
    $c = Get-Item -LiteralPath $Copia -Force
    if (-not $c -or -not $c.PSIsContainer) { "NO SE PUDO leer $Copia`: no existe o no es una carpeta"; exit 1 }
    $dir = $c.FullName
    $cam = @(Invoke-BuzonGit $dir @('status', '--porcelain')); if ($LASTEXITCODE) { 'NO SE PUDO leer git'; exit 1 }
    if ($cam) { "SIN GUARDAR $($cam.Count) cambios que git ve:"; $cam | Select-Object -First 40 }
    $sin = @(Invoke-BuzonGit $dir @('ls-files', '-o', '-i', '--directory', '--exclude-standard')); if ($LASTEXITCODE) { 'NO SE PUDO listar lo que git ignora'; exit 1 }
    $tot = 0; $mal = 0
    foreach ($s in $sin | Select-Object -Unique) {
        $p = Join-Path $dir ($s.TrimEnd('/') -replace '/', '\')
        $i = Get-Item -LiteralPath $p -Force
        if (-not $i) { "SIN MEDIR $s`: no se pudo leer"; $mal++; continue }
        if (($i.Attributes -band [IO.FileAttributes]::ReparsePoint) -or (Enlace-Bajo $dir $p)) { "SIN MEDIR $s`: es un enlace, no se sigue"; $mal++; continue }
        if ($i.PSIsContainer) {
            $m = Mide $p; $g = $m.GB
            if ($m.Fallo) { "SIN MEDIR ENTERO $s`: hay partes que no se pudieron leer"; $mal++ }
            if ($m.Enlaces) { "SIN MEDIR ENTERO $s`: tiene $($m.Enlaces) enlaces dentro"; $mal++ }
        } else { $g = $i.Length / 1GB }
        $tot += $g; if ($g -gt .02) { Linea 'SUELTO' $g $s '' }
    }
    $mas = if ($mal) { "al menos " } else { '' }
    'TOTAL ignorado por git: {0}{1:N2} GB en {2} entradas (arriba, solo las de mas de 20 MB)' -f $mas, $tot, $sin.Count
    if ($cam -or $sin) { exit 1 }; exit 0
}

# Que proyectos se miran.
$proyectos = @()
$rutas = if ($Todos) { @(Get-Registro) } else { @(if ($Proyecto) { $Proyecto } else { (Get-Location).ProviderPath }) }
foreach ($r in $rutas) {
    if (-not (Test-Path -LiteralPath $r)) { "AVISO $r`: no existe"; continue }
    try { $b = Get-Buzon -Proyecto $r } catch { "AVISO $($_.Exception.Message)"; continue }
    if (-not $b) { "SIN PROYECTO en $r`: no hay .ds-game-dev\project.json" }
    else {
        # Subcarpeta del proyecto dentro del repo: varios proyectos pueden compartirlo.
        $sub = if ($b.Raiz.Length -gt $b.Repo.TrimEnd('\').Length) { $b.Raiz.Substring($b.Repo.TrimEnd('\').Length + 1) } else { '' }
        $ya = $proyectos | Where-Object Repo -eq $b.Repo
        if ($ya) { $ya.Subs = @($ya.Subs) + $sub }
        else { $b | Add-Member -NotePropertyName Subs -NotePropertyValue @($sub); $proyectos += $b }
    }
}
if ($Todos -and -not $rutas) { 'SIN PROYECTOS registrados en esta maquina' }

$temp = [IO.Path]::GetTempPath()
$unidades = @(@($proyectos | ForEach-Object Repo) + $temp | ForEach-Object { [IO.Path]::GetPathRoot($_).ToUpperInvariant() } | Select-Object -Unique)
$antes = @{}; foreach ($u in $unidades) { try { $antes[$u] = (New-Object IO.DriveInfo($u)).AvailableFreeSpace } catch {} }

foreach ($b in $proyectos) {
    $Repo = $b.Repo
    "PROYECTO $($b.Titulo)  $Repo"
    if (-not $b.Git) { 'AVISO sin git: no se miran sus copias de trabajo'; continue }
    $lista = @(Invoke-BuzonGit $Repo @('worktree', 'list', '--porcelain'))
    if ($LASTEXITCODE -or -not $lista) { "AVISO git worktree list fallo en $Repo`: se salta este proyecto"; continue }
    $viva = @($lista | Where-Object { $_ -like 'worktree *' } | ForEach-Object { $_.Substring(9) -replace '/', '\' })
    $subs = @($b.Subs) + @(Invoke-BuzonGit $Repo @('ls-files', '--', ':(glob)**/.ds-game-dev/project.json') | ForEach-Object { ($_ -replace '/', '\') -replace '\\?\.ds-game-dev\\project\.json$', '' })
    $subs = @($subs | Sort-Object -Unique)
    foreach ($base in "$Repo\.worktrees", "$Repo\.claude\worktrees") {
        foreach ($d in Get-ChildItem -LiteralPath $base -Directory -Force) {
            if ($viva -notcontains $d.FullName) {
                $m = Mide $d.FullName
                if ($m.N -eq 0 -and -not $m.Fallo -and -not $m.Enlaces) { Linea 'VACIA' 0 $d.FullName 'no ocupa; puede ser la carpeta de una sesion abierta' }
                else { Linea 'MIRAR' $m.GB $d.FullName "ya no es copia de trabajo: $($m.N) archivos, $($m.Enlaces) enlaces" }
                continue
            }
            if ($d.Attributes -band [IO.FileAttributes]::ReparsePoint) { Linea 'MIRAR' 0 $d.FullName 'es un enlace: no se sigue'; continue }
            $cand = @($subs | ForEach-Object { if ($_) { "$($d.FullName)\$_\.ds-game-dev\build" } else { "$($d.FullName)\.ds-game-dev\build" } })
            $cand += @([Disco]::Targets($d.FullName))
            foreach ($c in $cand) { if (-not (Test-Path -LiteralPath $c)) { continue }
                if (Enlace-Bajo $d.FullName $c) { Linea 'MIRAR' 0 $c 'pasa por un enlace: no se sigue'; continue }
                $m = Mide $c; if ($m.GB -lt .05) { continue }
                # Solo es AUTO si git no sigue nada de dentro y todo lo de dentro esta ignorado.
                $rel = $c.Substring($d.FullName.Length + 1) -replace '\\', '/'
                $suyos = @(Invoke-BuzonGit $d.FullName @('ls-files', '--', ":(literal)$rel")); $mal = $LASTEXITCODE
                $libres = @(Invoke-BuzonGit $d.FullName @('ls-files', '-o', '--exclude-standard', '--', ":(literal)$rel")); if ($LASTEXITCODE) { $mal = $LASTEXITCODE }
                $null = Invoke-BuzonGit $d.FullName @('check-ignore', '-q', '--', $rel); $ign = $LASTEXITCODE
                if ($mal -or $ign -gt 1) { Linea 'MIRAR' $m.GB $c 'git no responde sobre lo que hay dentro' }
                elseif ($suyos -or $libres) { Linea 'MIRAR' $m.GB $c 'dentro hay archivos que git sigue o no ignora' }
                elseif ($ign) { Linea 'MIRAR' $m.GB $c 'la carpeta no esta ignorada entera en .gitignore' }
                elseif ($m.Ultimo -lt (Get-Date).AddDays(-1)) { Linea 'AUTO' $m.GB $c 'compilacion'; if ($Limpia) { Borra $m } }
                else { Linea 'EN USO' $m.GB $c 'compilacion reciente' } }
            foreach ($g in @(@(Invoke-BuzonGit $d.FullName @('ls-files', '-o', '-i', '--exclude-standard', '--directory')) + @(Invoke-BuzonGit $d.FullName @('ls-files', '-o', '--exclude-standard', '--directory')) | Where-Object { $_ -like '*/' -and $_ -notmatch '\.ds-game-dev/build|(^|/)target/' })) {
                $m = Mide (Join-Path $d.FullName ($g.TrimEnd('/') -replace '/', '\')); if ($m.GB -gt .3) { Linea 'MIRAR' $m.GB "$($d.FullName)\$g" 'git no lo protege' } }
        }
    }
}
if ($SoloProyecto) { exit 0 }

$t = Join-Path $temp 'claude'; $viejo = (Get-Date).AddDays(-$DiasTemporal)
$ds = @(@(Get-ChildItem "$t\s" -Directory -Force) + @(Get-ChildItem $t -Directory -Force | Where-Object Name -ne 's') | Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } | ForEach-Object FullName)
$ms = [Disco]::Varias($ds)
foreach ($m in $ms | Where-Object GB -gt .3 | Sort-Object GB -Descending) { Linea 'MIRAR' $m.GB $m.Ruta ('temporal de sesion; ultimo cambio {0:dd-MM}' -f $m.Ultimo) }
$p = $ms | Where-Object Ultimo -lt $viejo; 'TEMPORALES  {0} carpetas, {1:N1} GB; paradas hace mas de {2} dias: {3}, {4:N1} GB' -f $ms.Count, ($ms | Measure-Object GB -Sum).Sum, $DiasTemporal, @($p).Count, ($p | Measure-Object GB -Sum).Sum
$cb = Join-Path (Get-SkillRoot) 'scripts\clean-build-cache.ps1'
if (Test-Path -LiteralPath $cb) { if ($Limpia) { & $cb -Orphans } else { & $cb -Orphans -DryRun } }
else { "AVISO no encuentro $cb" }
foreach ($u in $unidades) { try { 'LIBRE {0} {1:N0} GB (antes {2:N0})' -f $u, ((New-Object IO.DriveInfo($u)).AvailableFreeSpace / 1GB), ($antes[$u] / 1GB) } catch {} }
