#!/usr/bin/env bash
# Reset the 1 GiB fake disk used to test the media_disk role.
#
# Runs ON the Proxmox host. From the Mac:
#   ssh pve 'bash -s' < tests/reset-fake-disk.sh            # like the Passport: GPT + old vfat
#   ssh pve 'bash -s' < tests/reset-fake-disk.sh -- media   # like a finished disk: GPT + ext4 "media"
#   ssh pve 'bash -s' < tests/reset-fake-disk.sh -- blank   # nothing on it at all
#
# Safety: it only ever touches loop devices backed by $IMG. It takes no
# device argument on purpose, so it cannot be pointed at a real disk.
set -euo pipefail

IMG=/var/tmp/fake.img
SIZE=1G
MODE=${1:-passport}   # passport | media | blank

case "$MODE" in
  passport | media | blank) ;;
  *) echo "usage: $0 [passport|media|blank]" >&2; exit 2 ;;
esac

# 1. Detach every loop device backed by the image (unmount its partitions first).
for dev in $(losetup -n -O NAME -j "$IMG"); do
  lsblk -nrpo MOUNTPOINT "$dev" | while read -r mnt; do
    if [[ -n "$mnt" ]]; then
      umount "$mnt"
      echo "unmounted $mnt"
    fi
  done
  losetup -d "$dev"
  echo "detached $dev"
done

# 2. Fresh image, attached with partition scanning (-P → /dev/loopNp1).
rm -f "$IMG"
truncate -s "$SIZE" "$IMG"
LOOP=$(losetup -fP --show "$IMG")
[[ "$LOOP" == /dev/loop* ]] || { echo "unexpected device: $LOOP" >&2; exit 1; }

if [[ "$MODE" == blank ]]; then
  echo "== fake disk ready (blank): $LOOP"
  exit 0
fi

# 3. One GPT partition at 1 MiB — the same offset the role will use, so the
#    "old signature comes back" trap can be tested.
parted -s "$LOOP" mklabel gpt mkpart fake 1MiB 100%
udevadm settle
PART="${LOOP}p1"
[[ -b "$PART" ]] || { echo "partition $PART did not appear" >&2; exit 1; }

# 4. Filesystem: old vfat (Passport today) or ext4 "media" (after the role ran).
if [[ "$MODE" == passport ]]; then
  mkfs.vfat -n OLD "$PART" >/dev/null
else
  mkfs.ext4 -q -F -L media -m 0 "$PART"
fi
udevadm settle

# 5. Show what is on it.
echo
echo "== fake disk ready ($MODE): $LOOP"
wipefs "$LOOP"
wipefs "$PART"
if grep -q '/dev/loop' /etc/fstab; then
  echo "WARNING: /etc/fstab still references a loop device" >&2
fi
