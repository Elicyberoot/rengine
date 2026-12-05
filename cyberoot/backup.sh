#!/usr/bin/env bash
# Daily backup of the reNgine-ng database and scan results. Keeps 30 days.
set -euo pipefail
REPO_DIR="${REPO_DIR:-/opt/rengine}"
DEST="${DEST:-/var/backups/rengine}"
RETENTION_DAYS="${RETENTION_DAYS:-30}"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
umask 077
mkdir -p "$DEST"
POSTGRES_USER="$(grep '^POSTGRES_USER=' "$REPO_DIR/.env" | cut -d= -f2-)"
POSTGRES_DB="$(grep '^POSTGRES_DB=' "$REPO_DIR/.env" | cut -d= -f2-)"
docker exec rengine-db-1 pg_dump -U "$POSTGRES_USER" "$POSTGRES_DB" | gzip > "$DEST/db-$TS.sql.gz"
docker run --rm -v rengine_scan_results:/data:ro -v "$DEST:/backup" alpine:3.20 \
  tar czf "/backup/scan_results-$TS.tar.gz" -C /data .
find "$DEST" -type f -mtime +"$RETENTION_DAYS" -delete
echo "$(date -u +%FT%TZ) backup ok: $DEST/*-$TS*"
