# commit-backend.ps1
# Stages all backend changes (including new files) and shows status before commit.
# Usage: .\commit-backend.ps1 "Your commit message"

param(
    [Parameter(Mandatory=$true)]
    [string]$Message
)

Set-Location $PSScriptRoot

Write-Host "Staging all backend changes..." -ForegroundColor Cyan
git add backend/

Write-Host "`nCurrent status:" -ForegroundColor Cyan
git status

Write-Host "`nUntracked files (should only be web build artifacts):" -ForegroundColor Yellow
git status --porcelain | Select-String "^\?\?"

$confirm = Read-Host "`nCommit with message '$Message'? (y/n)"
if ($confirm -eq 'y') {
    git commit -m $Message
    Write-Host "Committed." -ForegroundColor Green
    Write-Host "Run 'git push origin main' when ready." -ForegroundColor Cyan
} else {
    Write-Host "Aborted. Nothing committed." -ForegroundColor Red
}
