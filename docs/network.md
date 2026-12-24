# Network and remote access

Nothing in this setup is published to the internet: no port forwards, no
public reverse proxy. Remote access goes through [Tailscale](https://tailscale.com).
The router (a Deco mesh) is managed through its app only, so the few router
settings below are manual by nature.

## The media container on the tailnet

The Docker host (LXC `media`, see `ansible/README.md`) runs its **own Tailscale
node** named `media`. Radarr and Sonarr are reachable at
`http://media:<port>` from any device signed in to the same tailnet. **Jellyfin
has a proper HTTPS name**: Tailscale Serve publishes it on port 443 as
`https://media.<tailnet>.ts.net` (real certificate, tailnet only, no port to
type, not Funnel: nothing reaches the internet). Use that address in Infuse.

**qBittorrent** is served the same way at `https://media.<tailnet>.ts.net:8080`, and
only there: on the LAN its port is closed. The port must be the same on both
sides (8080 → 8080), because qBittorrent answers `401` to a request whose port is
not its own. All served apps are listed in `tailscale_serve_targets`.

Needs Tailscale to be connected on the client. Without it the name does not
resolve; at home the LAN address `http://<LXC LAN address>:8096` still works
(Jellyfin listens on the LAN, nothing is forwarded from outside).

The node is not a subnet router and not an exit node, and Tailscale SSH is off.
The container does not use MagicDNS itself (`--accept-dns=false`).

### One-time steps (by hand)

1. **Auth key.** In the Tailscale admin console: Settings → Keys → Generate auth
   key. Not reusable, not ephemeral, **expiry 1 day**, no tags. Copy it once.
2. **Store it encrypted**, never in the chat or in a plain file:

   ```bash
   cd ansible
   sops host_vars/media/tailscale.sops.yaml     # content: tailscale_auth_key: tskey-auth-...
   ```

3. **Run** `ansible-playbook media-lxc.yml`. The role joins the node as `media`
   only if it is not already on the tailnet; later runs ignore the key.
4. **Disable key expiry** for `media` (admin console → Machines → `media` → ⋯ →
   Disable key expiry). Otherwise the server drops off the tailnet after the
   node key expires (180 days by default).
5. Make sure **MagicDNS** is on for the tailnet (DNS page) and that the Tailscale
   app on the phone is signed in to the same tailnet.
6. **Enable HTTPS certificates** (admin console → DNS → HTTPS Certificates →
   Enable), then re-run the playbook: the role runs `tailscale serve --bg` for each
   entry of `tailscale_serve_targets`. Without step 6 the
   role stops with a message saying so. Privacy note: the name
   `media.<tailnet>.ts.net` ends up in public certificate-transparency logs;
   a randomly named tailnet reveals nothing about you (you can rename it).

After the key is used, delete it in the console (it is single-use anyway) and
remove the line from the sops file if you like; it is not needed again.

### Check

```bash
tailscale status            # on the Mac: `media` is listed
tailscale ping media        # expect "pong ... via <ip:port>" (direct), not "via DERP"
curl -sI https://media.<tailnet>.ts.net/health   # HTTP/2 200 (from a tailnet device)
curl -sI https://media.<tailnet>.ts.net:8080/    # HTTP/2 200 (qBittorrent)
curl -sI http://<LXC LAN address>:8080/          # must be refused
```

On the container: `pct exec 200 -- tailscale status`.

## Router (Deco) — optional

A DHCP reservation for the container's MAC (value: `proxmox_lxc_mac` in
`ansible/host_vars/pve/proxmox_lxc.sops.yaml`) keeps its LAN address stable.
It is **not required**: Ansible finds the current address at run time and the
clients use the tailnet name. The Deco app works from outside the home
network too.
