#!/usr/bin/env bash
# Deploys a signed release tag on the VPS. Installed as /usr/local/sbin/cc-deploy.
#   cc-deploy v1.0.0 | cc-deploy --rollback | cc-deploy --status
set -euo pipefail

REPO_URL=${REPO_URL:-https://github.com/VEXOREN/command-center.git}
SRC=/opt/command-center
SIGNERS=/etc/command-center/allowed_signers
STATE=/var/lib/command-center
STACK=/opt/stacks/uptime-kuma

die() { echo "ERROR: $*" >&2; exit 1; }
repo() { git -C "$SRC" "$@"; }
state() { cat "$STATE/$1" 2>/dev/null || true; }

checkout_verified() {
  local tag=$1
  [[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "bad tag name: $tag" >&2; return 1; }
  if ! repo rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
    repo fetch -q --no-tags origin "refs/tags/$tag:refs/tags/$tag" || return 1
  fi
  if ! repo -c gpg.format=ssh -c gpg.ssh.allowedSignersFile="$SIGNERS" verify-tag "$tag"; then
    repo tag -d "$tag" >/dev/null
    echo "signature check failed: $tag" >&2
    return 1
  fi
  # A valid old tag object must not be served under a newer name.
  if [ "$(repo cat-file tag "$tag" | sed -n '1,/^$/s/^tag //p')" != "$tag" ]; then
    repo tag -d "$tag" >/dev/null
    echo "tag object does not match its name: $tag" >&2
    return 1
  fi
  repo checkout -q -f --detach "$tag^{commit}"
}

# Runs inside conditions, where set -e is off, so every step is chained.
apply() {
  bash -n "$SRC/scripts/backup.sh" &&
    bash -n "$SRC/scripts/deploy.sh" &&
    docker compose -f "$SRC/stacks/uptime-kuma/compose.yaml" config -q &&
    install -m 700 "$SRC/scripts/backup.sh" /usr/local/sbin/backup.sh &&
    install -m 700 "$SRC/scripts/deploy.sh" /usr/local/sbin/cc-deploy &&
    install -m 644 "$SRC"/systemd/*.service "$SRC"/systemd/*.timer /etc/systemd/system/ &&
    install -D -m 644 "$SRC/stacks/uptime-kuma/compose.yaml" "$STACK/compose.yaml" &&
    systemctl daemon-reload &&
    systemctl enable -q heartbeat.timer backup.timer &&
    systemctl restart heartbeat.timer backup.timer &&
    docker compose -f "$STACK/compose.yaml" up -d --wait --wait-timeout 240 &&
    curl -fsS -m 10 -o /dev/null http://127.0.0.1:3001/
}

[ "$(id -u)" = 0 ] || die "run as root"
install -d -m 755 "$STATE"
exec 9>"$STATE/lock"
flock -n 9 || die "another deployment is running"

current=$(state current)
previous=$(state previous)

case "${1:-}" in
  --status) echo "current:  ${current:-none}"; echo "previous: ${previous:-none}"; exit 0 ;;
  --rollback) target=$previous; [ -n "$target" ] || die "no previous release" ;;
  v*) target=$1 ;;
  *) die "usage: cc-deploy vX.Y.Z | --rollback | --status" ;;
esac

[ -s "$SIGNERS" ] || die "missing $SIGNERS"
[ -d "$SRC/.git" ] || git clone -q --no-checkout --no-tags "$REPO_URL" "$SRC"

checkout_verified "$target" || die "nothing was changed"

if [ "${SKIP_BACKUP:-0}" != 1 ]; then
  echo "Backup before deployment..."
  systemctl start backup.service || die "backup failed, nothing was changed"
fi

echo "Deploying $target..."
if apply; then
  if [ "$target" != "$current" ]; then
    printf '%s\n' "$current" > "$STATE/previous"
    printf '%s\n' "$target" > "$STATE/current"
  fi
  echo "OK: $target is live"
  exit 0
fi

echo "Deployment of $target failed." >&2
if [ -z "$current" ] || [ "$current" = "$target" ]; then
  die "no other release to return to, check manually"
fi
echo "Returning to $current..." >&2
if checkout_verified "$current" && apply; then
  die "$target rejected, $current is live again"
fi
die "automatic rollback failed, see docs/runbook.md"
