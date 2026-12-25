# Threat model

## What is protected

1. The home network behind Tailscale.
2. Root access on the VPS.
3. Backups and the credentials stored on the VPS.
4. The alerts themselves: a silent monitor is worse than none.

## Scenarios

| Threat | Control | What remains |
|---|---|---|
| SSH brute force | Keys only, passwords off | Vulnerabilities in OpenSSH, covered by unattended upgrades |
| VPS taken over | Tailscale policy allows only 1514 and 1515 to the SIEM | The attacker can send false events and read local secrets |
| GitHub account taken over | Signed tags, signer list kept on the server | The attacker can still change what visitors see in the repository |
| Old release served as a new one | Tag name inside the signed object must match | A deliberate rollback is still possible for root |
| Persistence through SSH keys | File integrity monitoring, rule 100210 | Changes made while the SIEM is offline may be missed |
| Hosting provider access | Backups are encrypted, tokens have a narrow scope | LXC gives the host technical access to the disk |
| Backups deleted with stolen keys | Bucket keeps old versions for 30 days | The storage key can also delete versions, an append-only target would be stronger |

## Accepted risks

- The SIEM runs on a home PC. When it is off, only a limited number of events is buffered by the agent. Kuma can report that the port is closed.
- Docker shares the host kernel, and in LXC that kernel belongs to the provider.
