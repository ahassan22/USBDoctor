$lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'USB Doctor.lnk'
Remove-Item -LiteralPath $lnk -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath (Join-Path $env:APPDATA 'USBDoctor') -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "USB Doctor shortcut and settings removed. You can now delete this folder." -ForegroundColor Green
