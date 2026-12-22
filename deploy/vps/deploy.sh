#!/usr/bin/env bash
# Usage: ./deploy.sh <server-public-ip>
# Copies the backend to the Oracle VM and installs/updates it.
set -euo pipefail
IP="$1"
KEY="$HOME/.ssh/bloodbank_oracle"
DOMAIN="${IP//./-}.sslip.io"
HERE="$(cd "$(dirname "$0")" && pwd)"
SECRETS="$HERE/../../SECRETS.txt"
if [ ! -f "$SECRETS" ]; then
  echo "ADMIN_PHONE=9800000000" > "$SECRETS"
  echo "ADMIN_PASSWORD=$(openssl rand -base64 12 | tr -d '/+=')" >> "$SECRETS"
  chmod 600 "$SECRETS"
fi
source "$SECRETS"
SSH="ssh -i $KEY -o StrictHostKeyChecking=accept-new ubuntu@$IP"
$SSH "rm -rf /tmp/bloodbank-backend && mkdir -p /tmp/bloodbank-backend"
scp -i "$KEY" -q "$HERE/../../backend/"{core.js,server.js,schema.sql,package.json,package-lock.json} "$HERE/server-setup.sh" "ubuntu@$IP:/tmp/bloodbank-backend/"
$SSH "bash /tmp/bloodbank-backend/server-setup.sh '$DOMAIN' '$ADMIN_PHONE' '$ADMIN_PASSWORD'"
echo "API_URL=https://$DOMAIN"
