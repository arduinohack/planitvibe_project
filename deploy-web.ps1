# deploy-web.ps1
# Pushes current branch to git, builds Flutter web, and copies it to the droplet.
# Usage (run from the project root):
#   .\deploy-web.ps1 staging
#   .\deploy-web.ps1 prod
#
# staging → https://staging.planitvibe.com  → /opt/planitvibe-staging/web
# prod    → https://planitvibe.com          → /opt/planitvibe/web

param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("staging", "prod")]
    [string]$Target
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$frontend = Join-Path $PSScriptRoot "frontend"
$droplet  = "root@159.89.176.182"

if ($Target -eq "staging") {
    $apiBase   = "https://staging.planitvibe.com"
    $remoteWeb = "/opt/planitvibe-staging/web"
} else {
    $apiBase   = "https://planitvibe.com"
    $remoteWeb = "/opt/planitvibe/web"
}

Write-Host "=== Deploy target: $Target ===" -ForegroundColor Cyan
Write-Host "API base : $apiBase"
Write-Host "Remote   : ${droplet}:${remoteWeb}"
Write-Host ""

# --- Git push ---
Write-Host "Pushing current branch to origin..." -ForegroundColor Cyan
git push
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

# --- Flutter build ---
Write-Host "`nBuilding Flutter web (API_BASE=$apiBase)..." -ForegroundColor Cyan
Push-Location $frontend
flutter build web --dart-define=API_BASE=$apiBase
$buildExit = $LASTEXITCODE
Pop-Location
if ($buildExit -ne 0) { exit $buildExit }

# --- Copy to droplet ---
Write-Host "`nCopying build to droplet..." -ForegroundColor Cyan
scp -r "$frontend\build\web\*" "${droplet}:${remoteWeb}/"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

# --- Fix permissions ---
Write-Host "`nSetting permissions on droplet..." -ForegroundColor Cyan
ssh $droplet "chmod -R a+rX $remoteWeb"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`nWeb deploy complete for $Target." -ForegroundColor Green
Write-Host "Hard-refresh the browser (Ctrl+Shift+R) or use a private window to load the new build." -ForegroundColor Cyan
