#!/usr/bin/env bash
#
# backup.sh - creates a timestamped custom-format pg_dump of the local
# hotelbooking database running in the docker-compose "db" service.
#
# Usage:
#   ./scripts/backup.sh
#
# Output:
#   backups/hotelbooking_YYYYMMDD_HHMMSS.dump

set -euo pipefail

# --- config (override via env vars if needed) -------------------------------
DB_CONTAINER="${DB_CONTAINER:-hotelbooking-db}"
DB_NAME="${DB_NAME:-hotelbooking}"
DB_USER="${DB_USER:-app_admin}"
BACKUP_DIR="${BACKUP_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/backups}"
# -----------------------------------------------------------------------------

mkdir -p "$BACKUP_DIR"

timestamp="$(date +%Y%m%d_%H%M%S)"
backup_file="${BACKUP_DIR}/hotelbooking_${timestamp}.dump"

echo "==> Checking that container '${DB_CONTAINER}' is running..."
if ! docker ps --format '{{.Names}}' | grep -q "^${DB_CONTAINER}$"; then
    echo "ERROR: container '${DB_CONTAINER}' is not running. Start it with: docker compose up -d" >&2
    exit 1
fi

echo "==> Dumping database '${DB_NAME}' from container '${DB_CONTAINER}'..."
# -F c = custom format: compressed, supports parallel restore and
# selective table restore via pg_restore, unlike plain-text SQL dumps.
#
# pg_dump writes to stdout (no -f flag, no container-side file path at all)
# and the redirect below is handled entirely by the host shell, writing
# straight to ${backup_file}. This avoids `docker cp` and any /tmp/... path
# passed as a command argument, which is what trips up Git Bash / MSYS2 on
# Windows (it silently rewrites "/tmp/..." into a Windows path before
# docker ever sees it). No path translation issue is possible here because
# no container-side path is ever passed as an argument.
docker exec -e PGPASSWORD="${PGPASSWORD:-app_password}" "${DB_CONTAINER}" \
    pg_dump -U "${DB_USER}" -d "${DB_NAME}" -F c > "${backup_file}"

echo "==> Backup complete: ${backup_file}"
echo "    Size: $(du -h "${backup_file}" | cut -f1)"
