<div align="center">

<img src="images/banner.svg" alt="VEXOREN Command Center" width="100%"/>

![Uptime Kuma](https://img.shields.io/badge/Uptime_Kuma-2-3fb950?style=for-the-badge&labelColor=0d1117)
![Wazuh](https://img.shields.io/badge/Wazuh-4.14-58a6ff?style=for-the-badge&labelColor=0d1117)
![Tailscale](https://img.shields.io/badge/Tailscale-least_privilege-bc8cff?style=for-the-badge&labelColor=0d1117)
![restic](https://img.shields.io/badge/restic-encrypted_off--site-bc8cff?style=for-the-badge&labelColor=0d1117)
![Releases](https://img.shields.io/badge/Releases-SSH_signed-d29922?style=for-the-badge&labelColor=0d1117)
[![CI](https://img.shields.io/github/actions/workflow/status/VEXOREN/command-center/ci.yml?branch=main&style=for-the-badge&labelColor=0d1117&label=CI)](https://github.com/VEXOREN/command-center/actions)

**[Topology](#topology)** · **[Isolation](#1-isolation-the-vps-is-untrusted)** · **[Detections](#2-detections)** · **[Backups](#3-backups-that-were-restored)** · **[Signed releases](#4-signed-releases-and-rollback)** · **[Threat model](docs/threat-model.md)** · **[Runbook](docs/runbook.md)**

</div>

<br/>

A small VPS that watches my own projects, backs itself up, and reports to the **Wazuh SIEM in my home lab**. It is a system I use, not a demo: it faces the internet, so the design starts from the question *what happens when this server gets taken over?*

It builds on my [Wazuh SIEM Detection Lab](https://github.com/VEXOREN/wazuh-siem-detection-lab), which provides the manager, and on the [Nmap detection homelab](https://github.com/VEXOREN/homelab-ids-nmap-detection) underneath it.

**Skills shown:** Linux hardening, network segmentation with Tailscale policies, Docker on a constrained host, SIEM agent deployment, custom detection rules, file integrity monitoring, alert routing, encrypted backups with restore testing, signed deployments, CI, threat modelling.

<img src="images/stats.svg" alt="1 GB RAM, 2 open ports to the home lab, 4 custom rules, 3 of 3 bad release tags rejected" width="100%"/>

---

## What watches what

| Failure or event | Seen by | How I find out |
|---|---|---|
| A site is down or its certificate is about to expire | Uptime Kuma | Telegram |
| Kuma or the whole VPS is down | Heartbeat to healthchecks.io stops | Email |
| A backup failed or never started | A second healthchecks.io check | Email |
| The SIEM is offline | Uptime Kuma, TCP check on port 1514 | Telegram |
| Someone changes `authorized_keys` | Wazuh file integrity, rule 100210 | Telegram |
| A service account logs in from an unknown network | Wazuh, rule 100201 | Telegram |

> [!IMPORTANT]
> A monitor cannot report its own death. The heartbeat is sent only if Kuma answers locally, so silence covers both a dead server and a dead Kuma.

---

## Topology

<img src="images/topology.svg" alt="Topology: the VPS reaches two ports of the home SIEM and nothing else" width="100%"/>

| Component | Runs on | Reachable from |
|---|---|---|
| Uptime Kuma | VPS, Docker, 384 MB limit | My devices, over Tailscale HTTPS |
| Heartbeat, backup | VPS, systemd timers | Nothing, outbound only |
| Wazuh agent 4.14.11 | VPS | Nothing, outbound only |
| Wazuh manager 4.14.11 | Home lab VM | VPS on tcp 1514 and 1515, my devices |
| SSH | VPS | Internet, keys only |

---

## 1. Isolation: the VPS is untrusted

By default every device in a tailnet can reach every other one. With a subnet router at home, a compromised VPS would have had a path into my home network. The policy was changed before the server joined:

```json
"grants": [
  {"src": ["autogroup:owner"], "dst": ["*"],         "ip": ["*"]},
  {"src": ["tag:vps"],         "dst": ["tag:wazuh"], "ip": ["tcp:1514", "tcp:1515"]}
]
```

Checked from the VPS itself:

| Port on the SIEM | Purpose | Result |
|---|---|---|
| 1514 | Agent events | open |
| 1515 | Agent enrollment | open |
| 22 | SSH | blocked |
| 443 | Dashboard | blocked |

> [!WARNING]
> Docker publishes ports with its own firewall rules, which bypass UFW. The Kuma port is bound to `127.0.0.1`, and only `tailscale serve` exposes it.

---

## 2. Detections

Rules: [`wazuh/mikrus_rules.xml`](wazuh/mikrus_rules.xml). Alerts from level 12 reach my phone through [`wazuh/custom-telegram`](wazuh/custom-telegram).

| Rule | Level | Fires on | MITRE |
|---|---|---|---|
| 100200 | 0 | Expected login of the pulse account from my home range | |
| 100201 | ![level 12](https://img.shields.io/badge/level-12-f85149?style=flat-square) | The same account from any other address | T1078 |
| 100202 | 0 | PAM session noise of that account | |
| 100210 | ![level 12](https://img.shields.io/badge/level-12-f85149?style=flat-square) | `authorized_keys` added or modified | T1098.004 |

### Quiet, but not blind

My PC logs in to the VPS every 3 minutes to prove it is alive. That is about 480 expected logins a day, and muting the whole account would hide a stolen key.

<img src="images/blind-spot.svg" alt="The same login is silent from the known network and critical from anywhere else" width="100%"/>

### Tested, not assumed

- **100200 and 100201** with `wazuh-logtest`, using a login line from each network.
- **100210** with a real change on the VPS. Both the edit and its removal were caught in real time and arrived on Telegram:

```
Rule: 100210 (level 12)
File '/home/vexoren/.ssh/authorized_keys' modified
Mode: realtime
Changed attributes: size,mtime,md5,sha1,sha256
Size changed from '89' to '100'
```

Two test runs in the Wazuh dashboard, each with one edit and one removal:

![Four rule 100210 alerts from the VPS agent in Wazuh](images/wazuh-fim-alerts.png)

The newest of them, as it arrived on my phone (21:43 UTC is 22:43 in the dashboard):

<img src="images/telegram-alert.png" alt="Telegram alert: authorized_keys changed on the VPS, level 12, rule 100210, T1098.004" width="600"/>

> [!NOTE]
> Active Response is off. I want to know how the rules behave on real traffic before anything is allowed to block.

---

## 3. Backups that were restored

[`scripts/backup.sh`](scripts/backup.sh) runs daily and before every release:

1. Copies the live SQLite database with `.backup`, because copying the file of a running database can produce a broken copy.
2. Runs `PRAGMA integrity_check` on that copy.
3. Encrypts everything on the server with restic and sends it to Backblaze B2.
4. Keeps 7 daily, 4 weekly and 6 monthly copies, then checks the repository.
5. Reports success or failure to healthchecks.io.

The first backup was restored right away: the database passed the integrity check and listed its monitors. Steps for a real restore are in the [runbook](docs/runbook.md#restore-the-kuma-database).

---

## 4. Signed releases and rollback

<img src="images/release-pipeline.svg" alt="Release pipeline: signature, tag name, backup, apply, health check, return on failure" width="100%"/>

```bash
git tag -s v1.0.0 -m "v1.0.0" && git push origin v1.0.0
sudo cc-deploy v1.0.0      # on the VPS
sudo cc-deploy --rollback
```

- **The server pulls.** GitHub has no key to the VPS, and the VPS has no GitHub token.
- **The list of trusted signers lives on the server**, outside this repository. Taking over my GitHub account is not enough to deploy.
- **The image is pinned by digest**, so a rollback returns to the same image and not to whatever the tag points to now.

> [!CAUTION]
> A valid signature is not enough. An old signed tag can be pushed again under a newer name, and its signature still verifies. `deploy.sh` compares the name inside the signed object with the requested one.

[`tests/deploy_test.sh`](tests/deploy_test.sh) runs in CI with real SSH signatures and stubbed Docker:

| Case | Expected |
|---|---|
| Signed release | Deployed |
| Signed release that fails to start | Previous release returns |
| Tag signed with another key | Rejected |
| Unsigned tag | Rejected |
| Old tag under a new name | Rejected |
| Backup fails | Nothing changes |
| Manual rollback | Previous release returns |

---

## Build notes

<details>
<summary>Findings and how they were handled</summary>

| Finding | Why it matters | What I did |
|---|---|---|
| An SSH key I had not added was in root's `authorized_keys` | Its owner could log in as root. The comment pointed to the hosting provider | Checked the available logs for its fingerprint (0 logins), then removed it |
| The tailnet allowed every device to reach everything | A compromised VPS would have had a path to my home network | One narrow grant per role |
| `2-slim` image tag can change at any time | A rollback would not restore the old image | Pinned by digest |
| No swap in the container | One greedy process can take the server down | Memory limit on the Docker service, nothing is built on the server |

</details>

<details>
<summary>Limits I accept</summary>

- The SIEM runs on a home PC. When it is off, the agent buffers only a limited number of events.
- In LXC the kernel belongs to the provider, who also has technical access to the disk.
- The Wazuh files are installed on the manager by hand, outside `cc-deploy`.

</details>

---

## Lessons learned

- **Check who already has access** before adding your own hardening. The most important finding was in the default image.
- **Mute by context, not by account.** A quiet rule needs a loud twin.
- **A backup counts after a restore.**
- **Verify what a signature covers.** It proves who signed an object, not that the object is the one you asked for.
- **Leaving things out is a design decision.** An automation platform and a custom dashboard were dropped: on 1 GB of RAM they would cost more than they give.

## Next steps

- [x] Watch the SIEM port from Kuma, so a sleeping SIEM is visible
- [ ] Detection for new systemd units and timers (T1543.002, T1053.006)
- [ ] Backup storage key that cannot delete older copies
- [ ] Review the first weeks of real SSH traffic and tune the rules

---

## Repository layout

```
.
├── stacks/uptime-kuma/     compose file, image pinned by digest
├── systemd/                heartbeat and backup units
├── scripts/                backup.sh, deploy.sh
├── wazuh/                  custom rules and the Telegram integration
├── tests/                  release and rollback tests
├── docs/                   threat model, runbook, example env files
├── images/                 animated graphics and screenshots
└── .github/workflows/      linting, tests, secret scanning
```

*IP ranges in this repository are documentation examples. Secrets exist only on the servers.*
