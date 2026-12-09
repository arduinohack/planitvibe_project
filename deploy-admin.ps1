param(
    [ValidateSet("prod","staging")]
    [string]$Target = "staging"
)

$droplet = "root@159.89.176.182"

if ($Target -eq "prod") {
    $remote = "/opt/wandervibe/admin-web"
    $service = "wandervibe-admin"
} else {
    $remote = "/opt/planitvibe-staging/admin-web"
    $service = "planitvibe-admin-staging"
}

Write-Host "Deploying admin-web to $Target ($remote)..."
scp -r .\admin-web\* "${droplet}:${remote}/"
ssh $droplet "chmod -R a+rX $remote && sudo systemctl restart $service && sudo systemctl is-active $service"
Write-Host "Done. Hard-refresh the admin site."