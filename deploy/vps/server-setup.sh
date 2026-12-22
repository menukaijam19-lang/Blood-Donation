#!/usr/bin/env bash
# Runs ON the Oracle Cloud Ubuntu VM (as the ubuntu user, with sudo).
# Installs PostgreSQL, Node.js, Caddy (HTTPS) and the Blood Bank API. Safe to re-run.
set -euo pipefail
DOMAIN="$1"            # e.g. 129-154-1-2.sslip.io
ADMIN_PHONE="$2"
ADMIN_PASSWORD="$3"
APP=/opt/bloodbank

echo "==> Packages"
sudo apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq postgresql curl ca-certificates gnupg debian-keyring debian-archive-keyring apt-transport-https netfilter-persistent iptables-persistent >/dev/null
if ! command -v node >/dev/null || [ "$(node -v | cut -c2- | cut -d. -f1)" -lt 22 ]; then
  curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash - >/dev/null
  sudo apt-get install -y -qq nodejs >/dev/null
fi
if ! command -v caddy >/dev/null; then
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | sudo gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' | sudo tee /etc/apt/sources.list.d/caddy-stable.list >/dev/null
  sudo apt-get update -qq && sudo apt-get install -y -qq caddy >/dev/null
fi

echo "==> Firewall (Oracle images block 80/443 in iptables by default)"
for p in 80 443; do
  sudo iptables -C INPUT -p tcp --dport $p -m state --state NEW -j ACCEPT 2>/dev/null || sudo iptables -I INPUT 5 -p tcp --dport $p -m state --state NEW -j ACCEPT
done
sudo netfilter-persistent save >/dev/null

echo "==> PostgreSQL"
sudo id bloodbank >/dev/null 2>&1 || sudo useradd --system --home $APP --shell /usr/sbin/nologin bloodbank
sudo mkdir -p $APP /var/backups/bloodbank
if [ ! -f $APP/.env ]; then
  DBPW=$(openssl rand -hex 24)
  sudo -u postgres psql -qc "DO \$\$BEGIN IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='bloodbank') THEN CREATE ROLE bloodbank LOGIN PASSWORD '$DBPW'; ELSE ALTER ROLE bloodbank PASSWORD '$DBPW'; END IF; END\$\$;"
  sudo -u postgres psql -tAc "SELECT 1 FROM pg_database WHERE datname='bloodbank'" | grep -q 1 || sudo -u postgres createdb -O bloodbank bloodbank
  sudo tee $APP/.env >/dev/null <<ENV
DATABASE_URL=postgres://bloodbank:$DBPW@127.0.0.1:5432/bloodbank
JWT_SECRET=$(openssl rand -hex 32)
PORT=8080
HOST=127.0.0.1
ADMIN_PHONE=$ADMIN_PHONE
ADMIN_PASSWORD=$ADMIN_PASSWORD
ENV
fi

echo "==> App"
sudo cp /tmp/bloodbank-backend/core.js /tmp/bloodbank-backend/server.js /tmp/bloodbank-backend/schema.sql /tmp/bloodbank-backend/package.json /tmp/bloodbank-backend/package-lock.json $APP/
cd $APP && sudo npm ci --omit=dev --silent
sudo chown -R bloodbank:bloodbank $APP && sudo chmod 600 $APP/.env
sudo tee /etc/systemd/system/bloodbank.service >/dev/null <<UNIT
[Unit]
Description=Blood Bank API
After=network.target postgresql.service
Requires=postgresql.service

[Service]
User=bloodbank
WorkingDirectory=$APP
ExecStart=/usr/bin/node server.js
Restart=always
RestartSec=3
Environment=NODE_ENV=production
NoNewPrivileges=true
ProtectSystem=full

[Install]
WantedBy=multi-user.target
UNIT
sudo systemctl daemon-reload
sudo systemctl enable --now bloodbank >/dev/null 2>&1
sudo systemctl restart bloodbank

echo "==> HTTPS (Caddy)"
sudo tee /etc/caddy/Caddyfile >/dev/null <<CADDY
$DOMAIN {
	encode gzip
	reverse_proxy 127.0.0.1:8080
}
CADDY
sudo systemctl reload caddy || sudo systemctl restart caddy

echo "==> Nightly database backup (kept 14 days)"
sudo tee /etc/cron.d/bloodbank-backup >/dev/null <<CRON
30 2 * * * postgres pg_dump -Fc bloodbank > /var/backups/bloodbank/bloodbank-\$(date +\%F).dump && find /var/backups/bloodbank -name '*.dump' -mtime +14 -delete
CRON
sudo chown postgres /var/backups/bloodbank

sleep 3
curl -fsS http://127.0.0.1:8080/api/health && echo && echo "==> Done: https://$DOMAIN"
