# Installs UnHEIC for the current user.
#
#   1. Copies the app to %LOCALAPPDATA%\UnHEIC
#   2. Adds "Convert to JPEG / PNG" to the classic right-click menu (no admin needed)
#   3. On Windows 11, registers a signed "sparse package" so the entry also shows in
#      the main right-click menu. Windows only allows that for signed packages, so
#      this step self-signs one and asks (one UAC prompt) to trust that certificate.

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-StrictMode -Version 2

$root    = Split-Path -Parent $MyInvocation.MyCommand.Path
$app     = Join-Path $root 'build\app'
$dest    = Join-Path $env:LOCALAPPDATA 'UnHEIC'
$exe     = Join-Path $dest 'UnHEIC.exe'
$subject = 'CN=UnHEIC'   # must match Publisher in AppxManifest.xml
# Keep in sync with AppxManifest.xml and Images.Extensions in src\UnHEIC.cs
$extensions = '.heic', '.heif', '.hif', '.avif', '.jpg', '.jpeg', '.png', '.webp', '.bmp', '.tif', '.tiff', '.gif'

if (-not (Test-Path (Join-Path $app 'UnHEIC.exe'))) {
    Write-Host 'Building UnHEIC ...'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'build.ps1')
    if ($LASTEXITCODE -ne 0) { throw 'Build failed.' }
}

# --- 1. Copy files ------------------------------------------------------------
Get-AppxPackage -Name 'UnHEIC' | Remove-AppxPackage
Get-Process -Name 'UnHEIC' -ErrorAction SilentlyContinue |
    Where-Object { $_.Path -eq $exe } | Stop-Process -Force
if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
Copy-Item $app $dest -Recurse
Write-Host "Installed files to $dest"

# --- 2. Classic menu (Windows 10, and "Show more options" on Windows 11) -------
foreach ($ext in $extensions) {
    $shell = "HKCU:\Software\Classes\SystemFileAssociations\$ext\shell"
    $verbs = @()
    if ($ext -notin '.jpg', '.jpeg') { $verbs += ,@('UnHEIC.ToJpeg', 'Convert to JPEG', '--jpeg') }
    if ($ext -ne '.png')             { $verbs += ,@('UnHEIC.ToPng',  'Convert to PNG',  '--png') }
    foreach ($v in $verbs) {
        $key = Join-Path $shell $v[0]
        New-Item -Path (Join-Path $key 'command') -Force | Out-Null
        Set-ItemProperty -Path $key -Name 'MUIVerb' -Value $v[1]
        Set-ItemProperty -Path $key -Name 'Icon' -Value "`"$exe`",0"
        Set-ItemProperty -Path $key -Name 'MultiSelectModel' -Value 'Player'
        Set-ItemProperty -Path (Join-Path $key 'command') -Name '(default)' -Value "`"$exe`" $($v[2]) `"%1`""
    }
}
Write-Host 'Added classic right-click entries.'

# --- 3. Windows 11 main menu --------------------------------------------------
if ([Environment]::OSVersion.Version.Build -lt 22000) {
    Write-Host "`nDone. Right-click an image -> Convert to JPEG / Convert to PNG."
    return
}

function Find-SdkTool([string]$name) {
    $kits = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
    if (-not (Test-Path $kits)) { return $null }
    Get-ChildItem $kits -Recurse -Filter $name -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match '\\x64\\' } |
        Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
}
$makeappx = Find-SdkTool 'makeappx.exe'
$signtool = Find-SdkTool 'signtool.exe'
if (-not $makeappx -or -not $signtool) {
    Write-Warning ("Windows SDK tools (makeappx/signtool) not found, so the Windows 11 main-menu entry was skipped. " +
        "The entries are under 'Show more options'. Install the Windows SDK and run this again to get the main-menu entry.")
    return
}

$work = Join-Path $env:TEMP ("UnHEIC-pkg-" + [Guid]::NewGuid().ToString('N'))
$pkgDir = Join-Path $work 'pkg'
New-Item -ItemType Directory -Force $pkgDir | Out-Null
$cert = $null
try {
    Copy-Item (Join-Path $dest 'AppxManifest.xml') $pkgDir
    Copy-Item (Join-Path $dest 'Assets') $pkgDir -Recurse
    $msix = Join-Path $work 'UnHEIC.msix'
    & $makeappx pack /o /nv /d $pkgDir /p $msix | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'makeappx failed.' }

    # Throwaway code-signing certificate: used once here, then the private key is deleted,
    # so nothing else can ever be signed with the certificate this PC is asked to trust.
    $cert = New-SelfSignedCertificate -Type Custom -Subject $subject -FriendlyName 'UnHEIC context menu' `
        -KeyUsage DigitalSignature -CertStoreLocation 'Cert:\CurrentUser\My' -NotAfter (Get-Date).AddYears(10) `
        -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.3', '2.5.29.19={text}')
    & $signtool sign /fd SHA256 /sha1 $cert.Thumbprint /s My $msix | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'signtool failed.' }
    $cer = Join-Path $work 'UnHEIC.cer'
    Export-Certificate -Cert $cert -FilePath $cer | Out-Null

    Write-Host "`nWindows will now ask for permission to trust UnHEIC's package certificate (needed for the Windows 11 menu)."
    $trust = "Get-ChildItem Cert:\LocalMachine\TrustedPeople | Where-Object { `$_.Subject -eq '$subject' } | Remove-Item; " +
             "Import-Certificate -FilePath '$cer' -CertStoreLocation Cert:\LocalMachine\TrustedPeople | Out-Null"
    try {
        $p = Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -Wait -PassThru `
            -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', "`"$trust`""
        if ($p.ExitCode -ne 0) { throw "exit code $($p.ExitCode)" }
    } catch {
        Write-Warning "Certificate was not trusted ($($_.Exception.Message)). The entries are under 'Show more options' only."
        return
    }

    Add-AppxPackage -Path $msix -ExternalLocation $dest
    Write-Host 'Registered the Windows 11 menu entry.'
} finally {
    if ($cert) { Remove-Item "Cert:\CurrentUser\My\$($cert.Thumbprint)" -DeleteKey -ErrorAction SilentlyContinue }
    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "`nDone. Right-click an image -> Convert to -> JPEG / PNG."
