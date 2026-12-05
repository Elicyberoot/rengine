#!/usr/bin/env bash
# Daily update of nuclei templates inside the celery container.
set -euo pipefail
docker exec -u rengine rengine-celery-1 nuclei -update-templates -silent
echo "$(date -u +%FT%TZ) nuclei templates updated"
