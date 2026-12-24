# compose/

One folder per Docker Compose stack, deployed to the Docker host by Ansible.
Secrets come from `*.sops.yaml`, never from committed `.env` files: the role
renders the `.env` on the server (mode 0600).

| Stack | What | Deployed by | Docs |
|---|---|---|---|
| `media/` | Jellyfin, Radarr, Sonarr, qBittorrent | `ansible/roles/media_stack` | [docs/media-stack.md](../docs/media-stack.md) |

Image tags are pinned (dated comment in each file). Never use `latest`.
