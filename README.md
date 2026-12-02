# homelab

[![lint](https://github.com/batvando/homelab/actions/workflows/lint.yml/badge.svg)](https://github.com/batvando/homelab/actions/workflows/lint.yml)

My home infrastructure, built **as code**: a self-hosted media server and
private cloud on a used mini PC, with Home Assistant, monitoring and tested
backups. Later, the same repo grows an embedded Linux (Yocto) image with
A/B OTA updates for a Raspberry Pi 4.

The goal is a server I can rebuild from a blank disk with one command plus
a restore from backup, with nothing clicked by hand and not written down.

## Architecture

```mermaid
flowchart LR
    clients["iPhone · Apple TV · Mac"] -- LAN / Tailscale --> pve
    subgraph pve["Mini PC — Proxmox VE"]
        ha["Home Assistant OS (VM)"]
        docker["Docker: Jellyfin · Audiobookshelf · Samba · Grafana"]
    end
    pve -- restic --> cloud[("off-site backup")]
```

Details and reasons: [docs/architecture.md](docs/architecture.md).

## Stack

Proxmox VE · Ansible · Docker Compose · OpenTofu · Home Assistant OS ·
Jellyfin · Audiobookshelf · Samba · Tailscale · restic · Prometheus ·
Grafana · sops + age · GitHub Actions. Phase 2: Yocto / BitBake · RAUC.

## Roadmap

| Milestone | What | Status |
|---|---|---|
| P0 | Prep: hardware, repo, guardrails | 🟡 in progress |
| M1 | Base system: Proxmox + Ansible baseline, SSH, updates, firewall | ⚪ |
| M2 | Home Assistant migration Raspberry Pi → VM | ⚪ |
| M3 | Media + file stack (Jellyfin, Audiobookshelf, Samba, Tailscale) | ⚪ |
| M4 | Backups & disaster recovery (restic, tested restore drill) | ⚪ |
| M5 | Observability + a Python Prometheus exporter | ⚪ |
| M6 | Docs site and write-up | ⚪ |
| Y1–Y4 | Yocto image for the Pi 4, own layer, RAUC A/B OTA, build report tool | ⚪ |

## Repository layout

| Path | Contents |
|---|---|
| `ansible/` | Host and guest configuration (M1+) |
| `compose/` | One folder per Docker Compose stack (M3+) |
| `tofu/` | OpenTofu: Proxmox VMs / LXCs (later) |
| `exporter/` | Python Prometheus exporter (M5) |
| `docs/` | Architecture, decisions, write-ups |

## Security

- Nothing is exposed to the internet; remote access only via Tailscale.
- Secrets are committed only encrypted with [sops](https://github.com/getsops/sops)
  + [age](https://github.com/FiloSottile/age) (`*.sops.yaml`).
- [gitleaks](https://github.com/gitleaks/gitleaks) runs as a pre-commit hook
  and in CI; GitHub secret scanning with push protection is on.

## License

[MIT](LICENSE)
