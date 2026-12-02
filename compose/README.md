# compose/

One folder per Docker Compose stack (media, files, monitoring, ...),
deployed to the Docker host by Ansible. Secrets come from `*.sops.yaml`,
never from committed `.env` files.

**Milestone:** M3 — Media + file stack. Empty until then.
