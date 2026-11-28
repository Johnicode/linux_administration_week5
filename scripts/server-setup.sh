#!/usr/bin/env bash
# One-time server initialization on existing cPouta Server A.
# Existing weeks, sites, services, and databases are left untouched.
set -euo pipefail

MODEL="${1:-qwen2.5:0.5b}"
DEPLOY_USER="${DEPLOY_USER:-$(whoami)}"
APP_ROOT=/opt/chatapp
ENV_DIR=/etc/chatapp
ENV_FILE=$ENV_DIR/chatapp.env
SNIPPET=/etc/nginx/snippets/chatapp.conf
DB_NAME=chatapp
DB_USER=chatapp

echo "==> Checking server resources"
free -h
df -h /

echo "==> Listening ports currently in use"
sudo ss -ltnp | awk 'NR==1 || /LISTEN/'

echo "==> Installing required packages"
sudo apt-get update -y
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
    nginx mariadb-server python3-venv python3-pip rsync curl openssl

echo "==> Verifying MariaDB is not a read-only replica"
sudo systemctl enable --now mariadb
if [ "$(sudo mysql -N -e 'SELECT @@global.read_only;')" = "1" ]; then
    echo "ERROR: MariaDB is read-only (replica server). Deploy to Server A instead." >&2
    exit 1
fi

echo "==> Creating dedicated service user 'chatapp' and directories"
if ! id chatapp &>/dev/null; then
    sudo useradd --system --no-create-home --shell /usr/sbin/nologin chatapp
fi
sudo mkdir -p "$APP_ROOT/app" "$ENV_DIR"
sudo chown -R "$DEPLOY_USER:$DEPLOY_USER" "$APP_ROOT"
sudo chmod 755 "$APP_ROOT" "$APP_ROOT/app"

echo "==> Setting up MariaDB database and user"
if [ ! -f "$ENV_FILE" ]; then
    DB_PASSWORD="$(openssl rand -hex 24)"
    sudo mysql <<SQL
CREATE DATABASE IF NOT EXISTS \`$DB_NAME\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '$DB_USER'@'localhost' IDENTIFIED BY '$DB_PASSWORD';
ALTER USER '$DB_USER'@'localhost' IDENTIFIED BY '$DB_PASSWORD';
GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, ALTER, INDEX ON \`$DB_NAME\`.* TO '$DB_USER'@'localhost';
FLUSH PRIVILEGES;
SQL

    echo "==> Writing $ENV_FILE"
    sudo tee "$ENV_FILE" >/dev/null <<ENV
DB_HOST=127.0.0.1
DB_PORT=3306
DB_NAME=$DB_NAME
DB_USER=$DB_USER
DB_PASSWORD=$DB_PASSWORD
OLLAMA_URL=http://127.0.0.1:11434
OLLAMA_MODEL=$MODEL
HISTORY_LIMIT=10
ENV
    sudo chown root:chatapp "$ENV_FILE"
    sudo chmod 640 "$ENV_FILE"
else
    echo "    $ENV_FILE already exists – keeping existing password."
    sudo sed -i "s|^OLLAMA_MODEL=.*|OLLAMA_MODEL=$MODEL\vert{}" "$ENV_FILE"
fi

echo "==> Installing and starting Ollama (127.0.0.1:11434)"
if ! command -v ollama &>/dev/null; then
    curl -fsSL https://ollama.com/install.sh | sh
fi
sudo systemctl enable --now ollama
for _ in $(seq 1 30); do
    curl -fsS http://127.0.0.1:11434/api/tags >/dev/null 2>&1 && break
    sleep 2
done
ollama pull "$MODEL"

echo "==> Preparing Nginx snippet placeholder"
sudo mkdir -p /etc/nginx/snippets
if [ ! -f "$SNIPPET" ]; then
    echo "# Week 5 chatapp snippet – managed by deploy.sh" | sudo tee "$SNIPPET" >/dev/null
fi

echo "==> Server setup complete!"
