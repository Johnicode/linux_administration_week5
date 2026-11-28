#!/usr/bin/env bash
# Executed on Server A by GitHub Actions after rsyncing code to /opt/chatapp/app.
# Usage: bash /opt/chatapp/app/scripts/deploy.sh <git-sha>
set -euo pipefail

REVISION="${1:-unknown}"
APP_DIR=/opt/chatapp/app
VENV=/opt/chatapp/venv
ENV_FILE=/etc/chatapp/chatapp.env
SOCKET=/run/chatapp/gunicorn.sock
SNIPPET=/etc/nginx/snippets/chatapp.conf

cd "$APP_DIR"

echo "==> Setting up Python virtual environment and dependencies"
[ -d "$VENV" ] || python3 -m venv "$VENV"
"$VENV/bin/pip" install --quiet --upgrade pip
"$VENV/bin/pip" install --quiet -r requirements.txt

echo "$REVISION" > REVISION

echo "==> Applying database schema"
DB_NAME="$(sudo grep -E '^DB_NAME=' "$ENV_FILE" | cut -d= -f2)"
sudo mysql "$DB_NAME" < deploy/sql/schema.sql

echo "==> Updating Nginx snippet (/viikko5/)"
if ! sudo grep -REq '^\s*include\s+(/etc/nginx/)?snippets/chatapp\.conf\s*;' /etc/nginx/sites-enabled/; then
    echo "ERROR: snippets/chatapp.conf is not included in /etc/nginx/sites-enabled/." >&2
    exit 1
fi

NGINX_ACTION=reload
if ! id -nG www-data | grep -qw chatapp; then
    sudo usermod -aG chatapp www-data
    NGINX_ACTION=restart
fi

sudo cp -p "$SNIPPET" "$SNIPPET.bak" 2>/dev/null || true
sudo install -m 644 deploy/nginx/chatapp.conf "$SNIPPET"
if ! sudo nginx -t; then
    echo "ERROR: Invalid Nginx config, restoring previous snippet." >&2
    if [ -f "$SNIPPET.bak" ]; then sudo mv "$SNIPPET.bak" "$SNIPPET"; fi
    exit 1
fi
sudo rm -f "$SNIPPET.bak"
sudo systemctl "$NGINX_ACTION" nginx

echo "==> Updating and restarting chatapp.service"
sudo install -m 644 deploy/systemd/chatapp.service /etc/systemd/system/chatapp.service
sudo systemctl daemon-reload
sudo systemctl enable chatapp >/dev/null
sudo systemctl restart chatapp

echo "==> Verifying running version via Unix socket ($REVISION)"
for _ in $(seq 1 20); do
    BODY="$(sudo curl -fsS --unix-socket "$SOCKET" http://localhost/health 2>/dev/null | tr -d '\r\n' || true)"
    if [ "$BODY" = "$REVISION" ]; then
        echo "OK: version $REVISION is running."
        exit 0
    fi
    sleep 2
done

echo "ERROR: Application did not respond with expected revision $REVISION." >&2
sudo journalctl -u chatapp -n 50 --no-pager >&2
exit 1
