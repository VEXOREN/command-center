#!/usr/bin/env bash
set -euo pipefail

ping_hc() { curl -fsS -m 10 --retry 3 -o /dev/null "$BACKUP_HC_URL$1" || true; }
trap 'ping_hc /fail' ERR

STAGE=/var/backups/command-center
install -d -m 700 "$STAGE"
rm -f "$STAGE/kuma.db"
sqlite3 /opt/stacks/uptime-kuma/data/kuma.db ".timeout 10000" ".backup '$STAGE/kuma.db'"
[ "$(sqlite3 "$STAGE/kuma.db" 'PRAGMA integrity_check;')" = "ok" ]

restic backup --tag command-center \
  --exclude '/opt/stacks/uptime-kuma/data/kuma.db*' \
  /opt/stacks /etc /usr/local /var/lib/zapas "$STAGE"
restic forget --tag command-center --group-by tags \
  --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune
restic check

trap - ERR
ping_hc ""
