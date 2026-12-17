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
