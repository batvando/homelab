# CLAUDE.md — homelab repo

Guidance for Claude Code working in this repository. This repo is **public**.

## What this is
Home infrastructure as code: Proxmox VE on a used mini PC, Home Assistant OS
in a VM, a Docker stack (Jellyfin, Audiobookshelf, Samba, monitoring),
Tailscale for remote access, restic backups. Target design:
[docs/architecture.md](docs/architecture.md).

## Layout
| Path | Purpose | Milestone | Status |
|---|---|---|---|
| `ansible/` | Host + guest configuration (roles, playbooks, inventory) | M1 | active (`media_disk`, `proxmox_lxc`, `docker_host`, `media_stack`) |
| `compose/` | One folder per Docker Compose stack (`media/`: Jellyfin, Radarr, Sonarr, qBittorrent) | M3 | active |
| `scripts/` | Bash helpers (`proxmox/`, `media/ingest-from-usb.sh`, sops check) | all | active |
| `tofu/` | OpenTofu for Proxmox VMs/LXCs | later | empty |
| `exporter/` | Python Prometheus exporter | M5 | empty |
| `docs/` | Architecture, decisions, write-ups (MkDocs later) | all | active |
| `.github/workflows/` | CI: pre-commit + gitleaks (`lint.yml`) | P0 | active |

Update this table (and the README roadmap) when a directory gets real content.

## Ground rules
- **Everything as code.** Every change to the server lands here. If something
  must be done by hand (e.g. the router is app-only), document it in `docs/`.
  Goal: rebuild from a blank disk with one command + restore from backup.
- **Secrets only in `*.sops.yaml`**, encrypted with sops + age (rules in
  `.sops.yaml`). Never commit: private keys, `keys.txt`, `.env` files,
  tfstate, Home Assistant backups, decrypted copies. A pre-commit hook fails
  if a `*.sops.yaml` file is not encrypted.
- Ansible tasks that handle secrets use `no_log: true` (CI logs are public).
- **No personal data**: no real IPs/MACs/hostnames of home devices, no
  device inventory, no names, emails or locations. Use placeholders or
  encrypted vars.
- **Home Assistant internals are out of scope.** This repo hosts HA as a VM
  (creation, USB passthrough, backups); devices/automations live in HA's own
  backups, not here.
- Nothing is exposed to the internet; remote access is Tailscale only. Do not
  add port forwards or public reverse proxies.
- A backup does not count until a restore has been tested.
- If a secret is ever committed: **rotate it**, then clean history. Deleting
  the file is not enough.

## Commands
```bash
pre-commit install                 # once per clone
pre-commit run --all-files         # all hooks (gitleaks, yaml, whitespace, sops check)
sops path/to/file.sops.yaml        # create/edit an encrypted file (needs the age key)
sops -d path/to/file.sops.yaml     # print decrypted (never redirect into the repo)
```
The age private key lives at `~/.config/sops/age/keys.txt` (outside the repo,
backed up in the password manager).

```bash
cd ansible                                   # ansible.cfg, inventory and collections live here
ansible-galaxy collection install -r requirements.yml
ansible pve -m ping
ansible-playbook media-disk.yml --check --diff
ansible-playbook media-lxc.yml --check --diff    # Docker host LXC (see ansible/README.md)
ansible-lint                                 # run from ansible/ (see ansible/README.md)
```
Disk roles are tested on a fake loop device only (`ansible/tests/`); a wipe of
a real disk is run by the owner, never by Claude. Never address a disk as
`/dev/sdX`, and always pass `-e media_disk_device=...` spelled exactly.

TODO (M1): yamllint, test VM workflow.

## Workflow
- **Plan before code**: each milestone starts in plan mode; the owner reviews
  the plan before anything is built.
- **Claude writes** Ansible, Compose, OpenTofu, CI and Bash. The owner sets the
  requirements (including what must never happen), reviews every change and
  runs anything destructive. Code the owner can't explain doesn't merge.
- **Python is written by the owner first**, then reviewed by Claude
  (exporter, report tools). Don't generate Python components from scratch.
- Conventional Commits (`feat:`, `fix:`, `docs:`, `chore:`, `ci:`), scoped
  where useful (`feat(ansible): ...`). Commits are SSH-signed.
- From M1 on: work on a branch per change, open a PR, CI must pass.
- Prefer boring, well-documented tools; flag over-engineering.
