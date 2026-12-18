#!/usr/bin/env bash
# Copy one file or folder from a USB disk into the media inbox, then verify it.
# Run as root on the Proxmox host (the USB disks are plugged in there).
#
#   ingest-from-usb.sh [-n] [-d DEST] /dev/disk/by-id/<disk>-partN  SUBPATH
#
# The device must be a by-id path (never /dev/sdX: those letters change between
# boots, and the by-id name holds the serial, so it is typed by hand, never
# stored in this repo). SUBPATH is relative to the root of the partition.
#
# What it does:
#   1. mounts the partition read-only (or reuses an existing mount)
#   2. copies with rsync, skipping macOS junk (._* and .DS_Store), group media,
#      folders 2775 / files 664 (same as roles/media_disk)
#   3. re-reads source and copy and compares checksums (rsync -c, dry run)
#   4. unmounts what it mounted
# The source disk is never written to. Radarr/Sonarr rename and move the files
# from the inbox afterwards; nothing here touches media/.
set -euo pipefail

DEST=/mnt/media/inbox
DRY_RUN=0
MEDIA_MOUNT=/mnt/media

usage() {
  sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
  exit 2
}
die() { echo "ERROR: $*" >&2; exit 1; }

while getopts ':nd:h' opt; do
  case $opt in
    n) DRY_RUN=1 ;;
    d) DEST=$OPTARG ;;
    *) usage ;;
  esac
done
shift $((OPTIND - 1))
[[ $# -eq 2 ]] || usage
DEVICE=$1
SUBPATH=$2

[[ $EUID -eq 0 ]] || die "run as root (mount and --chown need it)"
[[ $DEVICE == /dev/disk/by-id/* ]] || die "device must be a /dev/disk/by-id/... path (never /dev/sdX)"
[[ -b $DEVICE ]] || die "not a block device (check the by-id name)"
[[ $SUBPATH != /* && $SUBPATH != *..* ]] || die "SUBPATH must be relative and contain no '..'"
[[ -d $DEST ]] || die "destination does not exist: $DEST"

# Never read from the media disk itself.
dev_real=$(readlink -f "$DEVICE")
media_src=$(findmnt -no SOURCE "$MEDIA_MOUNT" 2>/dev/null || true)
if [[ -n $media_src && $(readlink -f "$media_src") == "$dev_real" ]]; then
  die "that device is the media disk; pick the USB disk to copy FROM"
fi

# Mount read-only, unless it is already mounted (then reuse, and leave it be).
mounted_here=0
mnt=$(findmnt -no TARGET --source "$dev_real" 2>/dev/null | head -n1 || true)
if [[ -z $mnt ]]; then
  mnt=$(mktemp -d /mnt/ingest.XXXXXX)
  mounted_here=1
  mount -o ro,noatime "$dev_real" "$mnt"
fi
cleanup() {
  if [[ $mounted_here -eq 1 ]]; then
    umount "$mnt" && rmdir "$mnt"
  fi
}
trap cleanup EXIT

src="$mnt/$SUBPATH"
[[ -e $src ]] || die "not found on the disk: $SUBPATH"
# Folder: copy the folder itself (not just its contents) into DEST.
src_arg=${src%/}

EXCLUDES=(--exclude='._*' --exclude='.DS_Store' --exclude='.Spotlight-V100'
          --exclude='.Trashes' --exclude='.fseventsd')

# Enough room? (needs 10 % headroom)
need=$(du -sb --exclude='._*' --exclude='.DS_Store' "$src_arg" | cut -f1)
have=$(df --output=avail -B1 "$DEST" | tail -n1 | tr -d ' ')
(( have > need + need / 10 )) || die "not enough space in $DEST: need $need bytes, have $have"
echo "Source:      $SUBPATH ($(numfmt --to=iec "$need"))"
echo "Destination: $DEST"

if [[ $DRY_RUN -eq 1 ]]; then
  echo "--- dry run, nothing is copied ---"
  rsync -rtn --itemize-changes "${EXCLUDES[@]}" "$src_arg" "$DEST/"
  exit 0
fi

rsync -rtp --info=progress2 "${EXCLUDES[@]}" \
  --chown=root:media --chmod=D2775,F664 "$src_arg" "$DEST/"

# Verify: checksum both sides again. Any line starting with ">f" is a file that
# is missing or different. (exFAT has no permissions, so only content counts.)
echo "Verifying checksums ..."
diffs=$(rsync -rcn --out-format='%i %n' "${EXCLUDES[@]}" "$src_arg" "$DEST/" | grep '^>f' || true)
if [[ -n $diffs ]]; then
  echo "$diffs" >&2
  die "verification FAILED: the copy differs from the source"
fi
echo "OK: copy verified. Next: import it with Radarr/Sonarr (docs/media-stack.md)."
