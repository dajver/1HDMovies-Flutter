# Installs or updates 1HD Movies on Windows 10/11 without the SmartScreen
# "unrecognized app" prompt: curl.exe doesn't mark the download as coming from
# the internet, so the extracted exe isn't flagged.
#
# Run in PowerShell:
#   irm https://raw.githubusercontent.com/dajver/1HDMovies-Flutter/main/install.ps1 | iex

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$url = 'https://github.com/dajver/1HDMovies-Flutter/releases/latest/download/1HD-Movies-windows-x64.zip'
$dir = Join-Path $env:LOCALAPPDATA '1HD Movies'
$exe = Join-Path $dir 'one_hd_movies.exe'
$zip = Join-Path $env:TEMP '1HD-Movies-windows-x64.zip'

Write-Host 'Downloading the latest 1HD Movies...'
curl.exe -fL --progress-bar -o $zip $url
if ($LASTEXITCODE -ne 0) { throw "Download failed ($url)" }

# An update can't replace files of a running app.
Get-Process one_hd_movies -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe } | Stop-Process -Force
Start-Sleep -Milliseconds 500

if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
Expand-Archive -Path $zip -DestinationPath $dir
Remove-Item $zip
# In case a copy was ever extracted from a browser download.
Get-ChildItem $dir -Recurse | Unblock-File

$shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) '1HD Movies.lnk'
$link = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
$link.TargetPath = $exe
$link.WorkingDirectory = $dir
$link.Save()

Write-Host "Installed to $dir (Start menu: 1HD Movies). Run this again to update."
Start-Process $exe
