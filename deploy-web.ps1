# deploy-web.ps1
# Builds Flutter web, copies it to the droplet, and fixes permissions.
# Usage: .\deploy-web.ps1
# Run from the project root (C:\Users\wk_al\planitvibe_project)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$frontend = Join-Path $PSScriptRoot "frontend"
$droplet = "root@159.89.176.182"
$remoteWeb = "/opt/planitvibe-staging/web/we"

Write-Host "Building Flutter web..." -ForegroundColor Cyan
Push-Location $frontend
flutter build web --dart-define=API_BASE=https://planitvibe.com
if ($LASTEXITCODE -ne 0) { Pop-Location; exit $LASTEXITCODE }
Pop-Location

Write-Host "`nCopying build to droplet..." -ForegroundColor Cyan
scp -r "$frontend\build\web\*" "${droplet}:${remoteWeb}/"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`nSetting permissions on droplet..." -ForegroundColor Cyan
ssh $droplet "chmod -R a+rX $remoteWeb"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`nWeb deploy complete." -ForegroundColor Green
Write-Host "Hard-refresh the browser (Ctrl+Shift+R) to load the new build." -ForegroundColor Cyan
