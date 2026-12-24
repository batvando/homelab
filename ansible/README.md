# ansible/

Configuration of the Proxmox host and the guests (users, SSH, updates,
firewall, storage mounts, Docker host). Roles + playbooks, idempotent.

**Milestone:** M1 — Base system. Active: the `media_disk` role.

## Setup (once)

```bash
cd ansible
ansible-galaxy collection install -r requirements.yml   # pinned versions
ansible pve -m ping                                      # host `pve` = SSH alias in ~/.ssh/config
```

Secrets are sops-encrypted (`host_vars/pve/media_disk.sops.yaml`); the age key
must be available (`SOPS_AGE_KEY_FILE`). `ansible-lint` run from this folder
needs the collections in its own Ansible install: use that install's
`ansible-galaxy collection install -r requirements.yml`.

## `media_disk` — format and mount the media disk

Desired state: one GPT partition, ext4 labelled `media` (no reserved blocks),
mounted at `/mnt/media` by UUID with `nofail`, group `media` (GID 2000),
folders `downloads/ inbox/ media/` as `root:media`, mode `2775`.

```bash
ansible-playbook media-disk.yml --check --diff     # what would change
ansible-playbook media-disk.yml                    # converge (blank or already-ours disk)
ansible-playbook media-disk.yml -e media_disk_wipe=true   # FIRST TIME ONLY: erases the disk
```

Safety rules built into the role:

- The disk is addressed only by `/dev/disk/by-id/...` (name in the encrypted
  host vars). A bare `/dev/sdX` is rejected; `/dev/loopN` is allowed for tests.
- Without `media_disk_wipe=true` the role stops if the disk holds anything
  other than our ext4 `media` (it never touches foreign data).
- With `media_disk_wipe=true` it refuses if the disk already holds ext4
  labelled `media`, so a second wipe is impossible.
- `filesystem` runs with `force: false`: a rebuilt server mounts the existing
  disk, it never formats it.
- `--check` cannot simulate a wipe or a not-yet-created partition; in those
  cases it skips format and mount and says so.
- Messages show a by-id disk name as `/dev/disk/by-id/<redacted>` (it contains
  the serial). `-v` output still contains it: redact before pasting publicly.

### Test on a fake disk

Never test against the real disk. On the server, `tests/reset-fake-disk.sh`
builds a 1 GiB loop device (modes `passport` = GPT + old vfat, `media` = a
finished disk, `blank`):

```bash
ssh pve 'bash -s -- passport' < tests/reset-fake-disk.sh      # prints /dev/loopN
V="-e media_disk_device=/dev/loopN -e media_disk_mount_point=/mnt/media-test"
ansible-playbook media-disk.yml --check --diff $V             # read the "Target disk" line first
ansible-playbook media-disk.yml $V -e media_disk_wipe=true
```

The variable must be spelled exactly `media_disk_device`: Ansible silently
ignores an unknown `-e` name and would use the real disk from the sops file.
Before the next reset, remove the test line from `/etc/fstab` on the server.

## `proxmox_lxc` + `docker_host` — the Docker host (LXC)

`media-lxc.yml` creates an **unprivileged Debian 13 LXC** (VMID 200, name
`media`) on `pve` and installs Docker in it. Jellyfin, Radarr and Sonarr
(`compose/media/`) run in that Docker.

```bash
ansible-playbook media-lxc.yml --check --diff   # read-only; play 2 is skipped until the container exists
ansible-playbook media-lxc.yml                  # create + configure
ansible-playbook media-lxc.yml --tags smoke     # only re-run the Docker / GPU smoke tests
```

What the container gets, and why:

| Setting | Why |
|---|---|
| unprivileged, `nesting=1,keyctl=1` | needed for Docker inside an LXC without giving it host root |
| `/mnt/media` bind-mounted at `/data` | one filesystem for `inbox/` and `media/` → imports are atomic moves; the disk stays mounted by the host |
| GID idmap: container GID 2000 = host GID 2000 | files on the disk are group `media` (2000); the container sees the same number, so `2775` + group works without chown games. Other IDs use the normal `100000+` shift. Needs `root:2000:1` in the host's `/etc/subgid` (the role adds it) |
| `dev0` = `/dev/dri/renderD128`, owned by container GID 2100 | Quick Sync (VA-API) for Jellyfin. 2100 is a fixed container-side number (the template's own `kvm`/`render` GIDs move between releases); containers use it with `group_add`. The role re-applies this one line on an existing container |
| `/dev/net/tun` | Tailscale inside the container (next PR) |
| fixed MAC (encrypted var) + DHCP | the router reserves the address for the MAC (by hand, router is app-only); no IP is stored in the repo |
| `backup=0` on the data mount | vzdump must not copy the media disk |

How the second play finds the container: `proxmox_lxc` reads the container's
current address with `pct exec` and adds host `media` to the in-memory
inventory with `ProxyJump=pve`. The SSH key comes from
`~/.ssh/homelab.pub` on the machine running Ansible.

**AppArmor gate.** On Proxmox 9, Docker in an unprivileged LXC often fails with
a runc/AppArmor error. The `docker_host` smoke test (`hello-world`, `vainfo`)
fails the play on purpose if so. Only then set
`proxmox_lxc_apparmor_unconfined: true` (this container only), re-run, restart
the container (`pct reboot 200`, restarts only the container) and record it in
`docs/`. The default stays secure.

Limits: create-time options (cores, memory, mounts, features) are not
re-applied to an existing container: use `pct set`, then update the defaults.
Raw `lxc.*` lines are re-applied on every run, but a running container needs
`pct reboot` to pick them up (the role says so and does not do it).

## `tailscale` — the container on the tailnet

Runs in the same playbook after `docker_host`: installs Tailscale from its own
apt repository (key fingerprint pinned; Tailscale does not publish it, so the
pin only catches a later change) and joins the node as `media`
(`--accept-dns=false`, no routes, no SSH). The auth key is a secret
(`host_vars/media/tailscale.sops.yaml`, used with `no_log`) and is only needed
for the first join. Steps, including the manual ones (create the key, disable
node-key expiry), are in [docs/network.md](../docs/network.md).

## `media_stack` — Jellyfin, Radarr, Sonarr, qBittorrent

Part of `media-lxc.yml` (runs after `docker_host`). It copies
`compose/media/compose.yaml` to `/srv/compose/media`, renders the `.env` from
sops (mode 0600), runs `docker compose up -d`, waits for the four health
endpoints and sets Radarr's and Sonarr's naming and root folder through their
API (compares first, writes only what differs, so a second run is `changed=0`).
qBittorrent gets its API key from a first configuration file (written only if
there is none), then its preferences, categories and password over its API, and
is added to Radarr and Sonarr as their download client.

Secrets: `host_vars/media/media_stack.sops.yaml` holds
`media_stack_radarr_api_key` and `media_stack_sonarr_api_key` (random, made once
with `openssl rand -hex 16`; Compose passes them in as `*__AUTH__APIKEY`), plus
`media_stack_qbittorrent_api_key` (`qbt_` + 28 letters/digits, the only format
qBittorrent accepts) and `media_stack_qbittorrent_password`.

The role needs the folders under `media/` and `downloads/` on the disk. They are created by
`media_disk` (the host's root is not root inside the LXC). On an already
formatted disk, run `ansible-playbook media-disk.yml` once **without**
`media_disk_wipe`: it only adds the folders and refuses to touch anything else.

First-run steps that stay manual (users, library, Quick Sync toggle):
[docs/media-stack.md](../docs/media-stack.md).

## `samba` — the `inbox` share

Part of `media-lxc.yml`. Installs Samba in the LXC (no recommends: no AD
controller, no winbind) and shares `/data/inbox` as `inbox` for the login
`ingest` (password in `host_vars/media/samba.sops.yaml`, set once). Writes land
as `mediasvc:media`, files 664 / folders 2775. Interfaces: LAN and `tailscale0`
only; SMB3, signing mandatory, no NetBIOS. How to connect from the Mac:
[docs/media-stack.md](../docs/media-stack.md).
