<div align="center">

<img src="../images/threat-banner.svg" alt="Threat model. The starting point: assume this server will be taken over one day" width="100%"/>

![Assume](https://img.shields.io/badge/Assume-breach-f85149?style=for-the-badge&labelColor=0d1117)
![Blocks](https://img.shields.io/badge/Blocks-4_paths-3fb950?style=for-the-badge&labelColor=0d1117)
![Detects](https://img.shields.io/badge/Detects-1_path-58a6ff?style=for-the-badge&labelColor=0d1117)
![Limits](https://img.shields.io/badge/Limits-2_paths-d29922?style=for-the-badge&labelColor=0d1117)

**[Blast radius](#blast-radius)** · **[Attack paths](#attack-paths)** · **[Weak spots](#weak-spots-i-know-about)** · **[Runbook](runbook.md)** · **[Back to the project](../README.md)**

</div>

<br/>

This VPS faces the internet and runs on someone else's hardware. I do not ask *whether* it can be taken over, only **what the attacker gets when it happens**. What I protect, in order: my home network, root on the VPS, the backups with their keys, and the alerts themselves.

---

## Blast radius

<img src="../images/blast-radius.svg" alt="After a takeover the VPS and its secrets are lost, two SIEM ports stay reachable, the home network, my devices and the signing key are out of reach" width="100%"/>

> [!IMPORTANT]
> The limits were checked from the VPS itself: ports 1514 and 1515 on the SIEM are open, 22 and 443 are blocked, and my other server does not answer.

---

## Attack paths

<img src="../images/attack-paths.svg" alt="Seven attack paths, the control that meets each one and the risk that remains" width="100%"/>

- **Blocks:** the attack stops there.
- **Detects:** it can succeed, but my phone tells me.
- **Limits:** it can succeed, with less damage.

<details>
<summary>Text version</summary>

| Attack | Control | Effect | What remains |
|---|---|---|---|
| SSH brute force | Keys only, passwords off | Blocks | A flaw in OpenSSH itself, unattended upgrades shorten that window |
| Moving from the VPS to my home | Tailscale policy, two SIEM ports | Blocks | False events sent to the SIEM |
| Stolen GitHub account | Signed tags, signer list kept on the server | Blocks | Visitors see a changed repository |
| Old release replayed under a new name | The name inside the signed tag must match | Blocks | Root can still roll back on purpose |
| New SSH key added to keep access | File integrity monitoring, rule 100210 | Detects | Changes made while the SIEM is off may be missed |
| Backups deleted with the stolen key | Bucket keeps old versions for 30 days | Limits | The same key can delete versions |
| Hosting provider reads the disk | Off-site copies are encrypted | Limits | Live data and keys on the VPS are readable |

</details>

---

## Weak spots I know about

> [!WARNING]
> **The SIEM runs on a home PC.** When it is off, the agent buffers only a limited number of events. Uptime Kuma watches the port and tells me the SIEM is blind.

> [!WARNING]
> **The backup key can delete backups.** Storage that only accepts new data would close this gap. It is on the [next steps](../README.md#next-steps) list.

> [!NOTE]
> **The kernel is not mine.** In LXC it belongs to the provider, so a kernel flaw is patched on their schedule.

When an alert fires, the [runbook](runbook.md) says what to do first.
