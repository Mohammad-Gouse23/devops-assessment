#!/usr/bin/env bash
#
# restore.sh - restores a backup produced by backup.sh into a brand new
# database (not the live one), so you can verify the dump is good without
# touching current data.
#
# Usage:
#   ./scripts/restore.sh                      # restores the most recent backup
#   ./scripts/restore.sh path/to/backup.dump  # restores a specific backup file
#
# What it does:
#   1. Creates a new database, e.g. hotelbooking_restore_20260706_120000
#   2. pg_restores the dump into that new database
#   3. Runs row-count sanity checks and prints them for manual verification

set -euo pipefail

DB_CONTAINER="${DB_CONTAINER:-hotelbooking-db}"
DB_USER="${DB_USER:-app_admin}"
BACKUP_DIR="${BACKUP_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/backups}"

if ! docker ps --format '{{.Names}}' | grep -q "^${DB_CONTAINER}$"; then
    echo "ERROR: container '${DB_CONTAINER}' is not running. Start it with: docker compose up -d" >&2
    exit 1
fi

# --- resolve which backup file to restore -----------------------------------
if [ $# -ge 1 ]; then
    backup_file="$1"
else
    backup_file="$(ls -t "${BACKUP_DIR}"/hotelbooking_*.dump 2>/dev/null | head -n1 || true)"
    if [ -z "${backup_file}" ]; then
        echo "ERROR: no backup files found in ${BACKUP_DIR}. Run ./scripts/backup.sh first, or pass a path explicitly." >&2
        exit 1
    fi
fi

if [ ! -f "${backup_file}" ]; then
    echo "ERROR: backup file not found: ${backup_file}" >&2
    exit 1
fi

timestamp="$(date +%Y%m%d_%H%M%S)"
restore_db="hotelbooking_restore_${timestamp}"

echo "==> Restoring '${backup_file}' into fresh database '${restore_db}'..."

echo "==> Creating database ${restore_db}..."
docker exec -e PGPASSWORD="${PGPASSWORD:-app_password}" "${DB_CONTAINER}" \
    createdb -U "${DB_USER}" "${restore_db}"

echo "==> Running pg_restore..."
# pg_restore reads the dump from stdin (docker exec -i, no -t) instead of a
# container-side file path. This avoids `docker cp` and any /tmp/... argument
# entirely, which is what trips up Git Bash / MSYS2 on Windows (see
# backup.sh for details). The host file is piped in via plain shell
# redirection, which Git Bash handles correctly since it's never passed as
# an argv to docker itself.
docker exec -i -e PGPASSWORD="${PGPASSWORD:-app_password}" "${DB_CONTAINER}" \
    pg_restore -U "${DB_USER}" -d "${restore_db}" --no-owner --no-privileges \
    < "${backup_file}"

echo "==> Restore complete. Running verification queries against '${restore_db}'..."
docker exec -e PGPASSWORD="${PGPASSWORD:-app_password}" "${DB_CONTAINER}" \
    psql -U "${DB_USER}" -d "${restore_db}" -c \
    "SELECT
        (SELECT count(*) FROM hotel_bookings) AS hotel_bookings_rows,
        (SELECT count(*) FROM booking_events) AS booking_events_rows,
        (SELECT count(DISTINCT city) FROM hotel_bookings) AS distinct_cities,
        (SELECT count(DISTINCT org_id) FROM hotel_bookings) AS distinct_orgs;"

echo ""
echo "==> Restored into database: ${restore_db}"
echo "    Compare the counts above against the source database, e.g.:"
echo "    docker exec -e PGPASSWORD=${PGPASSWORD:-app_password} ${DB_CONTAINER} psql -U ${DB_USER} -d hotelbooking -c \\"
echo "      \"SELECT count(*) FROM hotel_bookings;\""
echo ""
echo "    Drop the restore test database when done:"
echo "    docker exec ${DB_CONTAINER} dropdb -U ${DB_USER} ${restore_db}"
