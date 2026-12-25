#!/usr/bin/env bash
# Checks deploy.sh with real SSH signatures and stubbed docker, systemctl and curl.
# Writes to /opt and /etc, so it runs only on a throwaway machine such as a CI runner.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run as root"; exit 1; }
for p in /opt/command-center /opt/stacks /var/lib/command-center /etc/command-center /usr/local/sbin/cc-deploy; do
  [ ! -e "$p" ] || { echo "$p exists, refusing to run here"; exit 1; }
done

here=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

mkdir "$tmp/bin"
cat > "$tmp/bin/docker" <<'STUB'
#!/bin/bash
[[ "$*" == *" up "* ]] && grep -q BROKEN /opt/stacks/uptime-kuma/compose.yaml && exit 1
exit 0
STUB
cat > "$tmp/bin/systemctl" <<STUB
#!/bin/bash
[ "\$*" = "start backup.service" ] && [ -e "$tmp/backup-fails" ] && exit 1
exit 0
STUB
printf '#!/bin/bash\nexit 0\n' > "$tmp/bin/curl"
chmod +x "$tmp"/bin/*

ssh-keygen -q -t ed25519 -N '' -f "$tmp/trusted"
ssh-keygen -q -t ed25519 -N '' -f "$tmp/other"
install -d /etc/command-center
echo "test namespaces=\"git\" $(cat "$tmp/trusted.pub")" > /etc/command-center/allowed_signers

repo=$tmp/repo
mkdir "$repo"
cp -r "$here"/{scripts,stacks,systemd} "$repo/"
cd "$repo"
git init -q -b main
git config user.name test
git config user.email test@example.com
git config gpg.format ssh

release() { # tag, key, marker
  echo "# $1 ${3:-}" >> stacks/uptime-kuma/compose.yaml
  git add -A
  git commit -qm "$1"
  git -c user.signingkey="$tmp/$2.pub" tag -s "$1" -m "$1"
}
release v1.0.0 trusted
release v1.1.0 trusted
release v1.2.0 trusted BROKEN
sed -i '/BROKEN/d' stacks/uptime-kuma/compose.yaml
release v1.3.0 other
git tag v1.4.0
git update-ref refs/tags/v1.5.0 "$(git rev-parse refs/tags/v1.0.0)"

export PATH="$tmp/bin:$PATH" REPO_URL="$repo/.git"
fail=0
check() { # description, wanted exit code, wanted live release, argument
  local rc=0 live
  bash "$here/scripts/deploy.sh" "$4" > "$tmp/log" 2>&1 || rc=$?
  live=$(cat /var/lib/command-center/current 2>/dev/null || true)
  if [ "$rc" = "$2" ] && [ "$live" = "$3" ] && grep -q "^# $3" /opt/stacks/uptime-kuma/compose.yaml; then
    echo "ok    $1"
  else
    echo "FAIL  $1 (exit $rc, live ${live:-none})"
    cat "$tmp/log"
    fail=1
  fi
}

check "signed release is deployed"              0 v1.0.0 v1.0.0
check "next signed release is deployed"         0 v1.1.0 v1.1.0
check "broken release returns to the last one"  1 v1.1.0 v1.2.0
check "tag signed with another key is rejected" 1 v1.1.0 v1.3.0
check "unsigned tag is rejected"                1 v1.1.0 v1.4.0
check "old tag under a new name is rejected"    1 v1.1.0 v1.5.0
check "missing tag is rejected"                 1 v1.1.0 v9.9.9
check "manual rollback works"                   0 v1.0.0 --rollback
touch "$tmp/backup-fails"
check "failed backup stops the deployment"      1 v1.0.0 v1.1.0
exit "$fail"
