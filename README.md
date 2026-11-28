# Week 5: CI/CD Pipeline and Self-Hosted LLM Chat

A Flask + Gunicorn web chat application served at `/viikko5/` on cPouta Server A, backed by a local Ollama LLM (`qwen2.5:0.5b`) and MariaDB, with automated testing and deployment via GitHub Actions.

## Architecture

~~text
Browser -> HTTP :80 -> Nginx (/viikko5/ snippet)
                         ├── /viikko5/static/ -> /opt/chatapp/app/static/
                         └── Unix socket (/run/chatapp/gunicorn.sock)
                               -> Gunicorn + Flask (chatapp user)
                                    ├── HTTP 127.0.0.1:11434 -> Ollama (qwen2.5:0.5b)
                                    └── TCP  127.0.0.1:3306  -> MariaDB (chatapp db)
~~

## Local Development and Testing

~~bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements-dev.txt
ruff check .
pytest
~~

## Server Setup (One-Time)

1. Run `bash scripts/server-setup.sh qwen2.5:0.5b` on Server A.
2. Add `include snippets/chatapp.conf;` inside the existing `server { }` block in `/etc/nginx/sites-available/default` and run `sudo nginx -t && sudo systemctl reload nginx`.
3. Create a dedicated ed25519 deploy key pair, add the public key to `~/.ssh/authorized_keys`, and store `CPOUTA_HOST`, `CPOUTA_USER`, `CPOUTA_SSH_KEY`, and `CPOUTA_KNOWN_HOSTS` as GitHub Actions repository secrets.

## CI/CD Pipeline

- **Pull requests and pushes:** Runs `ruff check .`, `pytest`, and `bash -n scripts/*.sh`.
- **Pushes to `main` (when tests pass):** Rsyncs the code to `/opt/chatapp/app/`, runs `scripts/deploy.sh <commit-sha>` (updates dependencies, DB schema, Nginx snippet, and `chatapp.service`), and verifies `/viikko5/health` returns the deployed Git commit SHA.
