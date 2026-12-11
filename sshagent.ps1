# Starts the OpenSSH Authentication Agent and adds the default key.
# Run once per session (or after reboot) so scp/ssh don't prompt for the key passphrase.

Start-Service ssh-agent -ErrorAction SilentlyContinue
ssh-add $env:USERPROFILE\.ssh\id_ed25519
