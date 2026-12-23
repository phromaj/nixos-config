# restic backup of the web stack (/opt) and ~/Developer to Cloudflare R2,
# run daily by web-stack-backup.service (modules/web-stack/backup.nix).
# Prepended by the Nix wrapper: PG_BIN. Credentials: the
# root-only $RESTIC_ENV_FILE (sops template).
#
# App databases are staged consistently (sqlite3 .backup, pg_dump) and their
# live files excluded (EXCLUDES). Retention: 7 daily + 4 weekly; snapshots share their blobs.
#
# R2 bucket lock (Cloudflare dashboard): data/ and snapshots/ cannot be
# deleted for 6 days, keys/ and config for 30, so a compromised host cannot
# wipe recent backups; index/ and locks/ stay unlocked. Nothing below deletes
# a snapshot younger than 6 days: the fallbacks drop weekly snapshots only.
#
# Size: the bucket gets 7 GB of R2's free 10 GB (a Cloudflare billing alert
# watches the account). Every run measures the real bucket (S3 listing) and
# fails closed: it aborts when the raw source exceeds half the bucket cap,
# drops the weeklies before a backup that could pass the cap,
# and fails when the cap is still exceeded after retention.
set -euo pipefail

if [ -z "${RESTIC_REPOSITORY:-}" ]; then
  set -a
  # shellcheck source=/dev/null
  . "${RESTIC_ENV_FILE:?}"
  set +a
fi
[ -n "${RESTIC_REPOSITORY:-}" ] || { echo "RESTIC_REPOSITORY unset" >&2; exit 1; }

STAGE=/var/tmp/web-stack-backup-stage
umask 077
rm -rf "${STAGE}"
mkdir "${STAGE}"
trap 'rm -rf "${STAGE}"' EXIT
mkdir "${STAGE}/sqlite"

LIMIT_BYTES=7000000000  # hard cap on the bucket: 7 GB (decimal, as R2 bills)
REPACK_BYTES=500000000  # prune rewrites at most this much before deleting
# Catch unexpected source growth before considering any retention changes.
# The separate bucket check also reserves space for the raw input and repack.
PREFLIGHT_BYTES=$((LIMIT_BYTES / 2))
# --keep-within 7d: everything younger than the 6-day bucket lock stays (two
# runs on the same day would otherwise delete a locked snapshot). Grouped by
# host only, so older snapshots with other paths age out too.
RETENTION=(--group-by host --keep-within 7d --keep-daily 7 --keep-weekly 4)
DAILY_ONLY=(--group-by host --keep-within 7d)  # fallback: drop the weeklies

human() { numfmt --to=si --suffix=B "${1:-0}" 2>/dev/null || echo "${1:-0} B"; }

# SQLite databases staged consistently below (src|stage-name).
# Their live files (+ WAL/SHM) are automatically appended to EXCLUDES so live
# and staged copies can never drift.
SQLITE_DBS=(
  "/opt/linkding/data/db.sqlite3|linkding.sqlite3"
  "/opt/linkding/data/tasks.sqlite3|linkding-tasks.sqlite3"
  "/opt/woodpecker/server/woodpecker.sqlite|woodpecker.sqlite"
  "/opt/beszel/data.db|beszel-data.db"
  "/opt/beszel/auxiliary.db|beszel-aux.db"
)

# Paths excluded from the backup. Single source of truth: reused for the
# restic --exclude flags AND for the pre-flight du measurement.
EXCLUDES=(
  /opt/paperless-db
  '/home/alice/Developer/**/node_modules'
  '/home/alice/Developer/**/.direnv'
)
for _entry in "${SQLITE_DBS[@]}"; do
  EXCLUDES+=("${_entry%%|*}*")
done
unset _entry
SOURCES=(/opt /home/alice/Developer)
RESTIC_EXCLUDES=()
DU_EXCLUDES=()
for _p in "${EXCLUDES[@]}"; do
  RESTIC_EXCLUDES+=(--exclude "${_p}")
  DU_EXCLUDES+=(--exclude="${_p}")
done
unset _p

# Bytes stored in the whole bucket, as R2 counts them (S3 ListObjectsV2,
# paged). Credentials go through a curl config on stdin, not argv.
BUCKET_URL=$(printf '%s' "${RESTIC_REPOSITORY}" | sed -E 's#^s3:(https://[^/]+/[^/]+).*#\1#')
bucket_bytes() {
  local page total=0 token=""
  local args=()
  while :; do
    args=(--data-urlencode "list-type=2")
    [ -z "${token}" ] || args+=(--data-urlencode "continuation-token=${token}")
    page=$(printf 'user = "%s:%s"\n' "${AWS_ACCESS_KEY_ID}" "${AWS_SECRET_ACCESS_KEY}" \
      | curl -fsS -m 60 -K - --aws-sigv4 "aws:amz:auto:s3" -G "${BUCKET_URL}" "${args[@]}") \
      || return 1
    total=$((total + $(printf '%s' "${page}" | { grep -o '<Size>[0-9]*' || true; } \
      | awk -F'>' '{s += $2} END {print s + 0}')))
    token=$(printf '%s' "${page}" | { grep -o '<NextContinuationToken>[^<]*' || true; } | cut -d'>' -f2)
    [ -n "${token}" ] || break
  done
  echo "${total}"
}
measure() {
  size=$(bucket_bytes) || { echo "ERROR: cannot measure the R2 bucket: no backup." >&2; exit 1; }
}

echo "==> repo check"
if ! restic cat config >/dev/null 2>&1; then
  echo "    repo missing -> restic init"
  restic init
fi

echo "==> sqlite-safe staging (app-aware copies)"
stage_sqlite() {
  local db="$1" out="$2"
  if [ ! -f "${db}" ]; then
    echo "    skip missing ${db}"
    return 0
  fi
  # .backup uses the sqlite backup API: consistent even while the app writes.
  sqlite3 "${db}" ".backup '${out}'"
  [ "$(sqlite3 "${out}" 'PRAGMA quick_check;')" = ok ] || {
    echo "ERROR: invalid SQLite backup: ${db}" >&2
    return 1
  }
  echo "    staged $(basename "${db}")"
}
for _entry in "${SQLITE_DBS[@]}"; do
  IFS='|' read -r _db _out <<<"${_entry}"
  stage_sqlite "${_db}" "${STAGE}/sqlite/${_out}"
done
unset _entry _db _out

echo "==> postgres-safe staging (paperless)"
# Restore the custom-format dump with pg_restore into an empty database.
if ! runuser -u postgres -- "${PG_BIN:?}/pg_dump" -h /run/postgresql -Fc paperless >"${STAGE}/paperless-db.dump"; then
  echo "ERROR: pg_dump failed - refusing to snapshot an inconsistent DB." >&2
  exit 1
fi
echo "    staged paperless-db.dump ($(human "$(wc -c <"${STAGE}/paperless-db.dump")"))"

echo "==> pre-flight: source size vs cap"
SRC_BYTES=$(du -sbc "${DU_EXCLUDES[@]}" "$STAGE" "${SOURCES[@]}" | awk 'END {print $1}')
if [ "${SRC_BYTES}" -gt "${PREFLIGHT_BYTES}" ]; then
  echo "ERROR: raw source ${SRC_BYTES} bytes exceeds the ${PREFLIGHT_BYTES}-byte budget." >&2
  exit 1
fi
measure
echo "    source $(human "${SRC_BYTES}"), bucket $(human "${size}")"
if [ $((size + SRC_BYTES + REPACK_BYTES)) -gt "${LIMIT_BYTES}" ]; then
  echo "    could pass the cap -> dropping the weekly snapshots BEFORE backup"
  restic forget "${DAILY_ONLY[@]}" --prune --max-repack-size "${REPACK_BYTES}"
  measure
  if [ $((size + SRC_BYTES + REPACK_BYTES)) -gt "${LIMIT_BYTES}" ]; then
    echo "ERROR: backup could exceed the $(human "${LIMIT_BYTES}") R2 cap." >&2
    exit 1
  fi
fi

echo "==> restic backup"
restic backup --exclude-caches "${STAGE}" "${SOURCES[@]}" "${RESTIC_EXCLUDES[@]}"

echo "==> retention (${RETENTION[*]}, hard cap $(human "${LIMIT_BYTES}"))"
# Prune on Sundays only: a pack repacked on a weekday could become unused
# while still under the 6-day bucket lock, and restic retries each locked
# deletion for minutes. Weekly, last Sunday's packs are already unlocked.
prune=()
[ "$(date +%u)" != 7 ] || prune=(--prune --max-repack-size "${REPACK_BYTES}")
restic forget "${RETENTION[@]}" "${prune[@]}"
measure
if [ "${size}" -gt "${LIMIT_BYTES}" ]; then
  echo "    still $(human "${size}") > cap -> dropping the weekly snapshots"
  restic forget "${DAILY_ONLY[@]}" --prune --max-repack-size "${REPACK_BYTES}"
  measure
fi
echo "    bucket now $(human "${size}")"
if [ "${size}" -gt "${LIMIT_BYTES}" ]; then
  echo "ERROR: bucket $(human "${size}") still exceeds the cap with daily snapshots only." >&2
  echo "       Run: du -xh --max-depth=1 /opt | sort -rh | head" >&2
  exit 1
fi

echo "==> check"
restic check --quiet
echo "backup complete $(date -Iseconds)"
