# Architecture

Target state for Phase 1: one used business mini PC running Proxmox VE,
hosting Home Assistant and a Docker-based media + file stack. Nothing is
exposed to the internet; remote access goes through Tailscale.

```mermaid
flowchart TB
    clients["Clients<br/>iPhone · Apple TV · MacBook"]
    ts(["Tailscale<br/>(remote access, no open ports)"])

    subgraph host["Mini PC — Proxmox VE (Dell OptiPlex 5060 Micro, i5-8500T)"]
        direction TB
        ha["VM: Home Assistant OS<br/>Zigbee USB stick passed through"]
        subgraph docker["Docker host (LXC or VM)"]
            direction LR
            jf["Jellyfin<br/>(iGPU transcode)"]
            abs["Audiobookshelf"]
            smb["Samba share"]
            mon["Prometheus · Grafana<br/>· exporters"]
        end
        disk[("Media disk (USB, ext4)<br/>later: mergerfs + SnapRAID")]
        restic["restic backups"]
    end

    cloud[("Cloud storage<br/>irreplaceable data only")]

    clients -- home LAN --> host
    clients -. away .-> ts -.-> host
    docker --- disk
    restic --> cloud
```

## Key decisions

| Decision | Why |
|---|---|
| Used business mini PC (Dell OptiPlex 5060 Micro, i5-8500T) | Cheap, low power, Intel Quick Sync for hardware transcoding |
| Proxmox VE as the base | Home Assistant OS needs its own VM; snapshots and backups of guests; keeps experiments away from the smart home |
| Jellyfin (not Plex) | Fully open source; no paywall on remote streaming |
| Tailscale, no port forwards | Remote access without exposing any service to the internet |
| ext4 on a single USB disk first | Simple; mergerfs + SnapRAID when there is more than one disk |
| restic | Encrypted, deduplicated backups; only irreplaceable data goes to the cloud |
| Everything as code (Ansible, Compose, OpenTofu) | The server can be rebuilt from a blank disk with one command plus a restore |
| Secrets with sops + age | The repo is public; secrets are committed only in encrypted form |

## Rebuild goal

A dead boot SSD should mean: install Proxmox, run one playbook, restore
from backup. The disaster-recovery drill in M4 proves it.
