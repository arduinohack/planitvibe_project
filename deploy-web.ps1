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

# SIG # Begin signature block
# MIIFcwYJKoZIhvcNAQcCoIIFZDCCBWACAQExCzAJBgUrDgMCGgUAMGkGCisGAQQB
# gjcCAQSgWzBZMDQGCisGAQQBgjcCAR4wJgIDAQAABBAfzDtgWUsITrck0sYpfvNR
# AgEAAgEAAgEAAgEAAgEAMCEwCQYFKw4DAhoFAAQUKhYfu8Ew4bJkC89KysBAfwUu
# j3WgggMMMIIDCDCCAfCgAwIBAgIQHEI22FVQR4dE12aqhMgqwDANBgkqhkiG9w0B
# AQsFADAcMRowGAYDVQQDDBFQbGFuSXRWaWJlIERlcGxveTAeFw0yNjEyMTMxNTI5
# MDhaFw0yNzEyMTMxNTQ5MDhaMBwxGjAYBgNVBAMMEVBsYW5JdFZpYmUgRGVwbG95
# MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAweQBOuRBEullo1S0NFVn
# 6ik2CF2lyXhWhU+NXrt8G714IqrxYWm0hrrOjEenIgwjcimQv1828vPVzXLeAU0F
# 058B8VoG8G6yHzuv/BmLRhRkxxMH9+fSQijzEUHpr5SPOHMvHm/9NoBLrA1qSwX8
# Zoqfj+2hYElq/Xfz8mef66dK5hThdCq4ZXY3FzwPZ2WxUTtiXS85TbYSFCPAJBIw
# W9ncJs6sJYrpDlVVReiZDhUHz9sVmNb0OAiykwy+6mtkuhhez/S3dTu0DN/gaj+t
# vt8Xfsop4gR9zbeZHpJtj2DN5k81KEzom4vwSV4x/9qt2cqJIlhYXdL8p8IvAI8S
# cQIDAQABo0YwRDAOBgNVHQ8BAf8EBAMCB4AwEwYDVR0lBAwwCgYIKwYBBQUHAwMw
# HQYDVR0OBBYEFPk7fgpaWVKDyFE63t9x8PMXZbIvMA0GCSqGSIb3DQEBCwUAA4IB
# AQCrkD2nUMoZNptVkcLNSyOaw+eV3bLom8DBKwlZ7UnqBf5NcnC189nG5Xlk24yu
# vZm/IOB5J0EmSmRw5PcCh/winESJsjUIGP0Xy2OaOCDgaBDWAQvYbqoa3IEYD1Bh
# wBW4LS2NTVPxKBzDkAFCiwmfx0UA8YvU7d95pKF2omAdv/DcF2x3O5Z4CW463f6a
# Igp6EcBHlw2nJwaH72J/R11iExe0QzcPLW7LUz3bx6tiTaULRmg/YZfKY1ck3GEN
# Kt0TLFl1qQdopKbselA2jgIvteYC6VCJtX0z3S3RJCZCbEKCbQqCQwPKj5Hx3ljQ
# GAxdj1752c+3otK0LJX4Ypk+MYIB0TCCAc0CAQEwMDAcMRowGAYDVQQDDBFQbGFu
# SXRWaWJlIERlcGxveQIQHEI22FVQR4dE12aqhMgqwDAJBgUrDgMCGgUAoHgwGAYK
# KwYBBAGCNwIBDDEKMAigAoAAoQKAADAZBgkqhkiG9w0BCQMxDAYKKwYBBAGCNwIB
# BDAcBgorBgEEAYI3AgELMQ4wDAYKKwYBBAGCNwIBFTAjBgkqhkiG9w0BCQQxFgQU
# du1SYH491vqUvAUYlrRtbkH25NkwDQYJKoZIhvcNAQEBBQAEggEAVpUa2Hic4KTs
# vcKiBex1+AhiAJwy6m+EQho2Ax5ALfU3uQarewXuRJdJtzhuZpknH/uJgC0uIQKL
# VglIDskK+mk3urjT3AIdQZi/6gzjkoCQ3ajRMIDduj6z9FXHg9VC8AuN1KEkN3f7
# V0ctRqqee8G8kh4UbGbyo3+NPW0fnHZbwj9ku9fIUlnRdnqvjUVahLyGupLIPju9
# RRS2wnBEdBdM05KfJn+7NAgRBM3OQWevVYyAMI7e5Y44VYNWq7c1fo+cmBihE3iY
# J0of+9qEMYbJLrHvycqU7JQt+giKWHyMSLvxqknYEifDDKtbfSsjcucdeHUthfZq
# mJh8EAmwrw==
# SIG # End signature block
