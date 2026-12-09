# test-suggest.ps1
param(
    [string]$Query = "Italian restaurant"
)

Write-Host "=== Test /api/plans/:id/suggest ===" -ForegroundColor Cyan

$token = Read-Host "Paste your Bearer token (the long JWT from browser Local Storage)"
$planId = Read-Host "Paste the plan ID"

if ([string]::IsNullOrWhiteSpace($token) -or [string]::IsNullOrWhiteSpace($planId)) {
    Write-Host "Token and plan ID are required." -ForegroundColor Red
    exit 1
}

$headers = @{
    "Authorization" = "Bearer $token"
    "Content-Type"  = "application/json"
}
$body = @{ query = $Query } | ConvertTo-Json

$uri = "https://planitvibe.com/api/plans/$planId/suggest"

Write-Host "`nCalling $uri ..." -ForegroundColor Yellow

try {
    $response = Invoke-RestMethod -Method Post -Uri $uri -Headers $headers -Body $body -ErrorAction Stop
    Write-Host "`nSuccess:" -ForegroundColor Green
    $response | ConvertTo-Json -Depth 5
}
catch {
    $status = $_.Exception.Response.StatusCode.value__
    $reader = [System.IO.StreamReader]::new($_.Exception.Response.GetResponseStream())
    $errorBody = $reader.ReadToEnd()
    Write-Host "`nFailed (HTTP $status):" -ForegroundColor Red
    Write-Host $errorBody
}