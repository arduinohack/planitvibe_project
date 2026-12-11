#!/bin/bash
# Update and restart the PlanItVibe API on the droplet.
# Usage: ./deploy-api.sh staging
#        ./deploy-api.sh prod

set -e

TARGET="${1:-}"

if [[ "$TARGET" == "staging" ]]; then
  DIR="/opt/planitvibe-staging"
  SERVICE="planitvibe-staging"
elif [[ "$TARGET" == "prod" ]]; then
  DIR="/opt/planitvibe"
  SERVICE="planitvibe-api"
else
  echo "Usage: $0 staging|prod"
  exit 1
fi

echo "=== $TARGET ==="
echo "Directory: $DIR"
echo "Service:   $SERVICE"
echo

cd "$DIR"
echo "Pulling latest..."
git pull

echo
echo "Restarting $SERVICE..."
sudo systemctl restart "$SERVICE"

echo
echo "Status:"
sudo systemctl status "$SERVICE" --no-pager -l | head -20

echo
echo "Done."
