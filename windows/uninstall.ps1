# Removes everything install.ps1 added.

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$dest    = Join-Path $env:LOCALAPPDATA 'UnHEIC'
$exe     = Join-Path $dest 'UnHEIC.exe'
$subject = 'CN=UnHEIC'
$extensions = '.heic', '.heif', '.hif', '.avif', '.jpg', '.jpeg', '.png', '.webp', '.bmp', '.tif', '.tiff', '.gif'

Get-AppxPackage -Name 'UnHEIC' | Remove-AppxPackage

foreach ($ext in $extensions) {
    foreach ($verb in 'UnHEIC.ToJpeg', 'UnHEIC.ToPng') {
        $key = "HKCU:\Software\Classes\SystemFileAssociations\$ext\shell\$verb"
        if (Test-Path $key) { Remove-Item $key -Recurse -Force }
    }
}

Get-Process -Name 'UnHEIC' -ErrorAction SilentlyContinue |
    Where-Object { $_.Path -eq $exe } | Stop-Process -Force
if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }

# The trusted package certificate lives in the machine store, so removing it needs admin.
if (Get-ChildItem Cert:\LocalMachine\TrustedPeople | Where-Object { $_.Subject -eq $subject }) {
    Write-Host "Windows will ask for permission to remove UnHEIC's package certificate."
    $untrust = "Get-ChildItem Cert:\LocalMachine\TrustedPeople | Where-Object { `$_.Subject -eq '$subject' } | Remove-Item"
    try {
        Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -Wait `
            -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', "`"$untrust`""
    } catch {
        Write-Warning "Certificate '$subject' left in Local Machine > Trusted People (permission declined)."
    }
}

Write-Host 'UnHEIC removed.'
