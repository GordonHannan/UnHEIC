# Builds UnHEIC for Windows into .\build\app
#
# Needs nothing but Windows itself: it compiles with the C# compiler that ships
# with .NET Framework 4.8 and downloads the image decoder (Magick.NET) from nuget.org.

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-StrictMode -Version 2

$root  = Split-Path -Parent $MyInvocation.MyCommand.Path
$build = Join-Path $root 'build'
$cache = Join-Path $build 'cache'
$app   = Join-Path $build 'app'

# Pinned decoder packages (name, version, SHA-256 of the .nupkg, files to take)
$magickVersion = '15.1.2'
$packages = @(
    @{ Id = 'magick.net-q8-x64'; Hash = '94A8D738FFE52971BA7CDCD972FBC6837FEBD3CF99E81CF56B15FC60E5616673'
       Files = @('lib/netstandard20/Magick.NET-Q8-x64.dll', 'runtimes/win-x64/native/Magick.Native-Q8-x64.dll') },
    @{ Id = 'magick.net.core'; Hash = 'F2D1086DFD8A58088CE33BC1EFC2C94878E4ECCCF4972228C133FD46F5C1DD6B'
       Files = @('lib/netstandard20/Magick.NET.Core.dll') }
)

if (Test-Path $app) { Remove-Item $app -Recurse -Force }
New-Item -ItemType Directory -Force $cache, $app, (Join-Path $app 'Assets') | Out-Null

# --- 1. Decoder -------------------------------------------------------------
Add-Type -AssemblyName System.IO.Compression.FileSystem
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
foreach ($p in $packages) {
    $nupkg = Join-Path $cache "$($p.Id).$magickVersion.nupkg"
    if (-not (Test-Path $nupkg)) {
        Write-Host "Downloading $($p.Id) $magickVersion ..."
        Invoke-WebRequest "https://api.nuget.org/v3-flatcontainer/$($p.Id)/$magickVersion/$($p.Id).$magickVersion.nupkg" -OutFile $nupkg -UseBasicParsing
    }
    $hash = (Get-FileHash $nupkg -Algorithm SHA256).Hash
    if ($hash -ne $p.Hash) {
        Remove-Item $nupkg -Force
        throw "Checksum mismatch for $($p.Id) (got $hash). Download removed; run the build again."
    }
    $zip = [IO.Compression.ZipFile]::OpenRead($nupkg)
    try {
        foreach ($file in $p.Files) {
            $entry = $zip.Entries | Where-Object { $_.FullName -eq $file }
            if (-not $entry) { throw "$file not found in $($p.Id)" }
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $app (Split-Path $file -Leaf)), $true)
        }
    } finally { $zip.Dispose() }
}

# --- 2. Icon and package logos (drawn here so no binary files live in the repo) ---
Add-Type -AssemblyName System.Drawing
function New-IconPng([int]$size) {
    $bmp = New-Object Drawing.Bitmap $size, $size
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.PixelOffsetMode = 'HighQuality'
    $s = $size / 32.0

    # rounded tile
    $r = 7 * $s; $d = 2 * $r
    $x = 1 * $s; $y = 1 * $s; $w = 30 * $s; $h = 30 * $s
    $tile = New-Object Drawing.Drawing2D.GraphicsPath
    $tile.AddArc($x, $y, $d, $d, 180, 90)
    $tile.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $tile.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $tile.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $tile.CloseFigure()
    $fill = New-Object Drawing.Drawing2D.LinearGradientBrush `
        (New-Object Drawing.PointF 0, 0), (New-Object Drawing.PointF 0, $size), `
        ([Drawing.Color]::FromArgb(255, 255, 159, 67)), ([Drawing.Color]::FromArgb(255, 238, 82, 83))
    $g.FillPath($fill, $tile)

    # sun + mountains
    $white = New-Object Drawing.SolidBrush ([Drawing.Color]::White)
    $g.SetClip($tile)
    $g.FillEllipse($white, 19.5 * $s, 6.5 * $s, 6 * $s, 6 * $s)
    $pts = @(
        (New-Object Drawing.PointF (1 * $s), (27 * $s)),
        (New-Object Drawing.PointF (11 * $s), (13 * $s)),
        (New-Object Drawing.PointF (17.5 * $s), (21.5 * $s)),
        (New-Object Drawing.PointF (21.5 * $s), (17 * $s)),
        (New-Object Drawing.PointF (31 * $s), (27 * $s)),
        (New-Object Drawing.PointF (31 * $s), (31 * $s)),
        (New-Object Drawing.PointF (1 * $s), (31 * $s))
    )
    $g.FillPolygon($white, [Drawing.PointF[]]$pts)
    $g.Dispose()

    $ms = New-Object IO.MemoryStream
    $bmp.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    return ,$ms.ToArray()
}

$assets = Join-Path $app 'Assets'
[IO.File]::WriteAllBytes((Join-Path $assets 'Square44x44Logo.png'),   (New-IconPng 44))
[IO.File]::WriteAllBytes((Join-Path $assets 'Square150x150Logo.png'), (New-IconPng 150))
[IO.File]::WriteAllBytes((Join-Path $assets 'StoreLogo.png'),         (New-IconPng 50))

# .ico = header + directory + PNG images
$sizes = 16, 20, 24, 32, 48, 256
$pngs = $sizes | ForEach-Object { ,(New-IconPng $_) }
$ico = New-Object IO.MemoryStream
$bw = New-Object IO.BinaryWriter $ico
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $dim = if ($sizes[$i] -ge 256) { 0 } else { $sizes[$i] }
    $bw.Write([byte]$dim); $bw.Write([byte]$dim); $bw.Write([byte]0); $bw.Write([byte]0)
    $bw.Write([uint16]1); $bw.Write([uint16]32)
    $bw.Write([uint32]$pngs[$i].Length); $bw.Write([uint32]$offset)
    $offset += $pngs[$i].Length
}
foreach ($png in $pngs) { $bw.Write([byte[]]$png) }
$bw.Flush()
$icoPath = Join-Path $build 'UnHEIC.ico'
[IO.File]::WriteAllBytes($icoPath, $ico.ToArray())

# --- 3. Compile ---------------------------------------------------------------
$fx  = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
$csc = Join-Path $fx 'csc.exe'
if (-not (Test-Path $csc)) { throw ".NET Framework 4.8 C# compiler not found at $csc" }
$netstandard = @((Join-Path $fx 'netstandard.dll'), (Join-Path $fx 'Facades\netstandard.dll')) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $netstandard) { throw 'netstandard.dll not found - .NET Framework 4.7.2 or newer is required.' }

$cscArgs = @(
    '/nologo', '/target:winexe', '/platform:x64', '/optimize+', '/codepage:65001',
    "/out:$(Join-Path $app 'UnHEIC.exe')",
    "/win32icon:$icoPath",
    "/r:$netstandard",
    "/r:$(Join-Path $app 'Magick.NET-Q8-x64.dll')",
    "/r:$(Join-Path $app 'Magick.NET.Core.dll')",
    (Join-Path $root 'src\UnHEIC.cs')
)
& $csc @cscArgs
if ($LASTEXITCODE -ne 0) { throw "Compile failed (csc exit code $LASTEXITCODE)." }

Copy-Item (Join-Path $root 'AppxManifest.xml') $app
Write-Host "Built: $app"
