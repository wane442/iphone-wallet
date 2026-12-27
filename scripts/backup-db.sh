#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${1:?Specify output directory}"
umask 077
mkdir -p "$1"
out="$1/finance-$(date +%Y%m%d-%H%M%S).db"
# SQLite backup API creates a coherent snapshot including WAL commits.
docker compose exec -T api python -c 'import sqlite3; src=sqlite3.connect("/data/finance.db"); dst=sqlite3.connect("/tmp/snapshot.db"); src.backup(dst); dst.close(); src.close()'
docker compose cp api:/tmp/snapshot.db "$out"
chmod 600 "$out"
docker compose exec -T api rm -f /tmp/snapshot.db
echo "$out"
