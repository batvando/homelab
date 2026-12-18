# Media stack: Jellyfin, Radarr, Sonarr

Runs in the Docker LXC (`ansible/media-lxc.yml`, stack in
`compose/media/compose.yaml`). Design: [architecture.md](architecture.md).

```
USB disk ──ingest-from-usb.sh──▶ inbox/ ──Radarr/Sonarr (move + rename)──▶ media/ ──▶ Jellyfin (read-only) ──▶ Infuse
```

| App | Port | Role |
|---|---|---|
| Jellyfin | 8096 | plays; metadata from TMDB; hardware transcoding (Quick Sync) |
| Radarr | 7878 | matches movies on TMDB, renames, moves into `media/movies` |
| Sonarr | 8989 | same for series (TVDB) into `media/tv` |

The ports are reachable on the home LAN and over Tailscale, nowhere else
(no port forwards). Jellyfin also has an HTTPS name on the tailnet
(`https://media.<tailnet>.ts.net`): see [network.md](network.md).

## Deploy

```bash
cd ansible
ansible-playbook media-lxc.yml --check --diff
ansible-playbook media-lxc.yml
```

Needs `host_vars/media/media_stack.sops.yaml` (API keys) and the folders
`media/movies`, `media/tv` on the disk (see `ansible/README.md`).
Updating an app = change the pinned tag in `compose.yaml`, re-run.

## Send files from the Mac (Samba share `inbox`)

The LXC shares **only** `inbox/`, with a login (user `ingest`). Files written
through it belong to the same account as Radarr/Sonarr's files (group `media`,
files 664, folders 2775), so the importers can move them. Finder's `._*`
metadata is kept in extended attributes, not as extra files.

1. **Get the password** (stored encrypted; this copies it to the clipboard
   without printing it):

   ```bash
   cd ansible && sops -d --extract '["samba_ingest_password"]' host_vars/media/samba.sops.yaml | pbcopy
   ```

2. **Finder → Go → Connect to Server**: `smb://<LXC LAN address>/inbox` at home,
   `smb://media/inbox` over Tailscale. User `ingest`, paste the password, tick
   "Remember in Keychain".
3. Copy the folder in (e.g. a season). Then import it with Radarr/Sonarr (below).

Samba listens only on the LAN side and the tailnet (nothing is forwarded from
the internet). SMB3 only, signing required, no guests. Rotate the password:
`pdbedit -x ingest` in the container, change the sops file, re-run the playbook.

## Bring a movie in

1. **Copy it into `inbox/`** (from a USB disk: below; from the Mac: the share above) (on the Proxmox host, USB disk plugged in; the disk
   is mounted read-only and is never written to):

   ```bash
   scripts/media/ingest-from-usb.sh -n /dev/disk/by-id/<usb-disk>-part<N> "Movies/<folder>"   # dry run
   scripts/media/ingest-from-usb.sh    /dev/disk/by-id/<usb-disk>-part<N> "Movies/<folder>"
   ```

   Skips macOS junk (`._*`, `.DS_Store`), sets group `media` / `2775` / `664`,
   then re-reads both sides and compares checksums. The by-id name holds the
   disk's serial: type it by hand, it is not stored in the repo.
2. **Check the file** (container errors, tracks, duration):

   ```bash
   docker run --rm -v /data/inbox:/in:ro --entrypoint /usr/lib/jellyfin-ffmpeg/ffprobe jellyfin/jellyfin:<tag> "/in/<folder>/<file>.mkv"
   docker run --rm -v /data/inbox:/in:ro --entrypoint /usr/lib/jellyfin-ffmpeg/ffmpeg  jellyfin/jellyfin:<tag> -v error -i "/in/<folder>/<file>.mkv" -map 0 -c copy -f null -
   ```

   No output from the second command = the whole file reads cleanly. Fix only
   what is broken (remux with `-c copy`); never re-encode by default.
3. **Radarr → Movies → Import / Manual import** the folder in `/data/inbox`,
   operation **Move**. Check the match (title, year, TMDB id) before confirming.
   Result: `media/movies/Title (Year) [tmdbid-N]/Title (Year) [tmdbid-N].mkv`.
   No hand renaming.
4. Jellyfin picks it up on the next library scan (Dashboard → Scan library).

Series: same flow with Sonarr (`/data/inbox`, import, Move). **Sonarr is
deployed and configured, but not yet proven with a real show.**

## First run by hand (state that lives in the apps)

Do these once; the app config lives in `/srv/appdata` on the LXC (not on the
USB disk). Admin passwords go into the password manager.

1. **Radarr and Sonarr:** open the UI, create the admin user (Settings → General →
   Authentication: *Forms*, required for all). Radarr: add the TMDB-based
   metadata is built in; nothing else to add for manual imports. The API key is
   fixed by Ansible (do not regenerate it).
2. **Jellyfin:** setup wizard → admin user → library *Movies*, folder `/media/movies`,
   metadata language and country, TMDB. Enable *Prefer embedded titles* off,
   *Save artwork into media folders* **off** (the library is read-only).
3. **Hardware transcoding:** Dashboard → Playback → Transcoding → *Intel QuickSync (QSV)*
   or *VAAPI*, device `/dev/dri/renderD128`, enable the codecs the iGPU
   supports (H.264, HEVC; tone-mapping if HDR is used). Direct play does
   not prove it: force a transcode (lower the quality in a client) and check the
   ffmpeg log under Dashboard → Logs for `-hwaccel` and low CPU use.
4. **Infuse:** add share → Jellyfin → address `https://media.<tailnet>.ts.net`
   (Tailscale Serve, see [network.md](network.md); Tailscale must be connected),
   user and password. At home without Tailscale: `http://<LXC LAN address>:8096`.

## Decisions and limits

- Docker image tags are pinned, with the lookup date in `compose.yaml`.
- Jellyfin's `/media` is read-only: only Radarr/Sonarr change the library.
- Subtitles downloaded by Infuse are not written by Jellyfin; where Infuse keeps them
  is checked in practice (see PROGRESS in the owner's notes), not assumed.
- Backups of `/srv/appdata` (Jellyfin watch state, Radarr/Sonarr config) are M4:
  until a restore is tested, they are **not backed up**.
