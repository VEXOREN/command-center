# command-center

Monitoring, backups and detection for my own projects, running on a 1 GB LXC VPS and a Wazuh server in my home lab.

```mermaid
flowchart LR
  subgraph vps[VPS, 1 GB RAM]
    kuma[Uptime Kuma]
    hb[heartbeat timer]
    bk[backup timer]
    agent[Wazuh agent]
  end
  subgraph home[Home lab]
    siem[Wazuh manager]
  end
  sites[Public sites]
  hc[healthchecks.io]
  b2[(Backblaze B2)]
  tg[Telegram]
  gh[GitHub signed tag]
  me[My devices]

  kuma -->|HTTP checks| sites
  kuma --> tg
  hb -->|only if Kuma responds| hc
  bk -->|encrypted restic| b2
  bk -->|success or failure| hc
  agent -->|Tailscale, 1514 and 1515 only| siem
  siem -->|level 12 and up| tg
  gh -->|pulled and verified| vps
  me -->|Tailscale| kuma
```

## What it does

| Part | Purpose |
|---|---|
| Uptime Kuma | Site availability and certificate expiry, reachable only over Tailscale |
| Heartbeat | Catches a dead VPS or a dead Kuma, which Kuma cannot report itself |
| restic | Daily encrypted off-site backup with a consistent SQLite copy |
| Wazuh | Auth logs and file integrity from the VPS, with custom rules |
| `deploy.sh` | Installs a signed tag, checks health, returns to the last release on failure |

## Security decisions

- **SSH uses keys only.** Panels bind to `127.0.0.1` and are published only inside the tailnet, because Docker port publishing bypasses UFW.
- **The VPS is treated as untrusted.** Its Tailscale tag can reach two ports on the SIEM and nothing else. The home network stays out of reach if the VPS is taken over.
- **Deployments need a signature.** The server accepts only tags signed with a key that never leaves my machine. The list of trusted signers lives on the server, outside this repository, so access to the GitHub account alone is not enough to deploy.
- **The server holds no GitHub credentials.** It pulls a public repository.
- **Muting noise must not create a blind spot.** Rule 100200 silences an expected login only from its known network. Rule 100201 raises the same login from anywhere else to level 12.
- **Active Response is off.** Detections are tuned before anything is allowed to block.

More in [docs/threat-model.md](docs/threat-model.md).

## Detections

| Rule | Event | Level | ATT&CK |
|---|---|---|---|
| 100200, 100202 | Expected heartbeat login | 0 | |
| 100201 | The same account from an unknown network | 12 | T1078 |
| 100210 | `authorized_keys` changed | 12 | T1098.004 |

Rules 100200 and 100201 were checked with `wazuh-logtest`. Rule 100210 was checked with a real file change, from the VPS to a Telegram alert.

## Deploying

```bash
git tag -s v1.0.0 -m "v1.0.0"
git push origin v1.0.0
ssh vps sudo cc-deploy v1.0.0
ssh vps sudo cc-deploy --rollback
```

Every deployment takes a backup first. The Wazuh files are installed on the manager by hand. Failure scenarios are covered in [docs/runbook.md](docs/runbook.md).

IP ranges in this repository are documentation examples and secrets exist only on the servers.
