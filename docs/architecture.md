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
        subgraph docker["Docker host (unprivileged LXC)"]
            direction LR
            jf["Jellyfin<br/>(iGPU transcode)"]
            abs["Audiobookshelf"]
            arr["Radarr · Sonarr<br/>(import + rename)"]
            qbt["qBittorrent<br/>(tailnet only)"]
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
    qbt -- downloads --> arr
    arr -- "inbox, downloads → media<br/>(move or hardlink)" --> jf
    restic --> cloud
```

## Key decisions

| Decision | Why |
|---|---|
| Used business mini PC (Dell OptiPlex 5060 Micro, i5-8500T) | Cheap, low power, Intel Quick Sync for hardware transcoding |
| Proxmox VE as the base | Home Assistant OS needs its own VM; snapshots and backups of guests; keeps experiments away from the smart home |
| Jellyfin (not Plex) | Fully open source; no paywall on remote streaming |
| Docker host = unprivileged LXC (VMID 200), not a VM | Lighter (RAM matters next to the HAOS VM) and the iGPU is shared with the host instead of dedicated. Gate passed on Proxmox 9.3: Docker runs with AppArmor **on** (no `unconfined`). Trade-off: a kernel bug reaches the host, and the disk needs a GID idmap (see `ansible/README.md`) |
| Tailscale, no port forwards | Remote access without exposing any service to the internet |
| ext4 on a single USB disk first | Simple; mergerfs + SnapRAID when there is more than one disk |
| Radarr / Sonarr rename and import media | Match against TMDB/TVDB and rename to one convention; no home-grown renamer |
| One filesystem: `downloads/`, `inbox/`, `media/` | Imports are atomic moves (or hardlinks), never copies or half-written files |
| Jellyfin mounts the library read-only | Only the importers write to `media/` |
| restic | Encrypted, deduplicated backups; only irreplaceable data goes to the cloud |
| Everything as code (Ansible, Compose, OpenTofu) | The server can be rebuilt from a blank disk with one command plus a restore |
| Secrets with sops + age | The repo is public; secrets are committed only in encrypted form |

## Rebuild goal

A dead boot SSD should mean: install Proxmox, run one playbook, restore
from backup. The disaster-recovery drill in M4 proves it.

## Media library

Jellyfin's canonical naming; the provider ID in brackets makes matching exact.

```
media/
├── movies/Title (Year) [tmdbid-N]/Title (Year) [tmdbid-N].mkv
│                                  Title (Year) [tmdbid-N].bg.srt
├── tv/Show (Year) [tvdbid-N]/Season 01/Show (Year) - S01E01 - Episode Title.mkv
└── audiobooks/Author/Book Title/…
```

Nothing is written into `media/` by hand: new files land in `inbox/` (or
`downloads/`, from qBittorrent), and Radarr/Sonarr rename and move them, or hardlink
them while a torrent still seeds. Infuse connects to
Jellyfin directly, so Jellyfin's metadata is the single source of truth.
