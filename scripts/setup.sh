#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -e .env ]]; then
  umask 077
  python3 - <<'PY2'
import secrets
from pathlib import Path
Path(".env").write_text("ADMIN_TOKEN="+secrets.token_urlsafe(48)+"\nINGEST_TOKEN="+secrets.token_urlsafe(48)+"\nDEFAULT_BUDGET=1200000\nCARD_ALIASES={}\n")
PY2
fi
chmod 600 .env
docker compose up -d --build
printf 'Secrets: .env (inspect only on your server). API: http://127.0.0.1:8788\n'
