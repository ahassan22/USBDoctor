# Adds a "USB Doctor" shortcut to the desktop. Nothing else is installed.
$here   = Split-Path -Parent $MyInvocation.MyCommand.Path
$script = Join-Path $here 'USBDoctor.ps1'
if (-not (Test-Path $script)) { Write-Host "USBDoctor.ps1 not found next to Install.ps1" -ForegroundColor Red; exit 1 }

# Unblock files that came from a downloaded zip
Get-ChildItem -Path $here -Recurse -File | Unblock-File -ErrorAction SilentlyContinue

$desktop = [Environment]::GetFolderPath('Desktop')
$ws  = New-Object -ComObject WScript.Shell
$lnk = $ws.CreateShortcut((Join-Path $desktop 'USB Doctor.lnk'))
$lnk.TargetPath       = 'powershell.exe'
$lnk.Arguments        = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`""
$lnk.WorkingDirectory = $here
$icon = Join-Path $here 'assets\usbdoctor.ico'
if (Test-Path $icon) { $lnk.IconLocation = "$icon,0" } else { $lnk.IconLocation = "$env:SystemRoot\System32\imageres.dll,30" }
$lnk.Description      = "USB Doctor - FieldBuilt by Ahmed Hassan"
$lnk.Save()

Write-Host ""
Write-Host "USB Doctor installed." -ForegroundColor Green
Write-Host " - Desktop shortcut: USB Doctor"
Write-Host " - When it opens, Windows asks for administrator permission. Click Yes: repairs need it."
