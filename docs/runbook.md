# Runbook

## Kuma is down, healthchecks.io sent an alert

```bash
sudo docker ps -a
sudo docker logs --tail 50 uptime-kuma
free -h; df -h /
sudo docker start uptime-kuma
```

No SSH either: use the provider's web console.

## A release broke something

```bash
sudo cc-deploy --status
sudo cc-deploy --rollback
```

If the backup itself is broken and blocks the deployment: `sudo SKIP_BACKUP=1 cc-deploy vX.Y.Z`.

A rollback restores configuration and the image, not the database. After a Kuma upgrade that migrated its database, restore the copy made just before the deployment.

## Restore the Kuma database

```bash
sudo bash -c 'set -a; . /etc/restic.env; restic snapshots'
sudo bash -c 'set -a; . /etc/restic.env; restic restore SNAPSHOT --target /root/restore --include /var/backups/command-center'
sudo sqlite3 /root/restore/var/backups/command-center/kuma.db 'PRAGMA integrity_check;'
sudo docker stop uptime-kuma
sudo rm -f /opt/stacks/uptime-kuma/data/kuma.db-wal /opt/stacks/uptime-kuma/data/kuma.db-shm
sudo cp /root/restore/var/backups/command-center/kuma.db /opt/stacks/uptime-kuma/data/kuma.db
sudo docker start uptime-kuma
sudo rm -r /root/restore
```

## Alert: SSH keys changed (rule 100210)

1. Was it me? Check the time against my own work.
2. If not, keep the evidence: `sudo cp -p FILE /root/evidence-keys`, `sudo journalctl -u ssh --since "-1 day"`, `last` if installed.
3. Remove the unknown key and list active sessions with `who`.
4. Remove the VPS from the tailnet in the Tailscale console.
5. Rotate every secret stored on the server: Telegram, storage key, healthchecks URLs.
6. Rebuild the server from this repository and the last clean backup instead of cleaning it.
