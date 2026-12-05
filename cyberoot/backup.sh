#!/usr/bin/env bash
# Daily backup of the reNgine database and scan results. Keeps 30 days.
set -euo pipefail
REPO_DIR="${REPO_DIR:-/opt/rengine}"
DEST="${DEST:-/var/backups/rengine}"
RETENTION_DAYS="${RETENTION_DAYS:-30}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
umask 077
mkdir -p "$DEST"
cd "$REPO_DIR"
set -a; . ./.env; set +a
docker compose exec -T db pg_dump -U "$POSTGRES_USER" "$POSTGRES_DB" | gzip > "$DEST/db-$TS.sql.gz"
docker run --rm -v "${COMPOSE_PROJECT_NAME:-rengine}_scan_results:/data:ro" -v "$DEST:/backup" alpine \
  tar czf "/backup/scan_results-$TS.tar.gz" -C /data .
find "$DEST" -type f -mtime +"$RETENTION_DAYS" -delete
echo "$(date -u +%FT%TZ) backup ok: $DEST/*-$TS*"
