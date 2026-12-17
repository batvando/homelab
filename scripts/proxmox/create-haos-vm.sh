#!/usr/bin/env bash
# Create the Home Assistant OS VM on the Proxmox host.
#
# Run as root on the Proxmox host:
#   HAOS_MAC=xx:xx:xx:xx:xx:xx ./create-haos-vm.sh
#
# - Pinned HAOS version, image verified against the GitHub release SHA-256.
# - The VM is created but NOT started: the cutover order (old HA host off
#   first, Zigbee stick moved, then start) is a manual, checked step.
# - Fixed MAC so the router's DHCP reservation survives a rebuild. The real
#   MAC is kept out of this public repo; pass it in via HAOS_MAC.
# - Refuses to touch an existing VMID (not a re-apply tool; OpenTofu later).
set -euo pipefail

HAOS_VERSION="${HAOS_VERSION:-18.4}"
HAOS_SHA256="${HAOS_SHA256:-756ec485b1b153099ca53e88a5eebd63a801d56b791afe5c6d63ef94a35dc02d}"
VMID="${VMID:-100}"
VM_NAME="${VM_NAME:-haos}"
STORAGE="${STORAGE:-local-lvm}"
BRIDGE="${BRIDGE:-vmbr0}"
CORES="${CORES:-2}"
MEMORY_MB="${MEMORY_MB:-4096}"
DISK_SIZE="${DISK_SIZE:-32G}"
# USB devices to pass through: space-separated vendor:product IDs (see lsusb).
# Default: dresden elektronik ConBee II. USB_IDS="" passes through nothing.
# Matched by ID, so the port doesn't matter for passthrough, but keep Zigbee
# sticks away from USB 3 ports (2.4 GHz noise).
USB_IDS="${USB_IDS-1cf1:0030}"
: "${HAOS_MAC:?set HAOS_MAC (locally administered, e.g. 52:xx:xx:xx:xx:xx)}"

IMG_NAME="haos_ova-${HAOS_VERSION}.qcow2"
IMG_URL="https://github.com/home-assistant/operating-system/releases/download/${HAOS_VERSION}/${IMG_NAME}.xz"
WORKDIR="/var/tmp/haos-${HAOS_VERSION}"

usb_args=()
read -ra usb_ids <<<"$USB_IDS"
for id in "${usb_ids[@]}"; do
  if [[ ! "$id" =~ ^[0-9a-fA-F]{4}:[0-9a-fA-F]{4}$ ]]; then
    echo "invalid USB ID '$id' in USB_IDS; expected vendor:product, e.g. 1cf1:0030" >&2
    exit 1
  fi
  usb_args+=("--usb$((${#usb_args[@]} / 2))" "host=${id}")
done

if qm status "$VMID" &>/dev/null; then
  echo "VMID $VMID already exists; refusing to overwrite." >&2
  exit 1
fi

mkdir -p "$WORKDIR"
cd "$WORKDIR"
if [[ ! -f "$IMG_NAME" ]]; then
  echo ">> Downloading HAOS $HAOS_VERSION"
  curl -fL --retry 3 -o "${IMG_NAME}.xz" "$IMG_URL"
  echo "${HAOS_SHA256}  ${IMG_NAME}.xz" | sha256sum -c -
  xz -d "${IMG_NAME}.xz"
fi

echo ">> Creating VM $VMID ($VM_NAME)"
qm create "$VMID" \
  --name "$VM_NAME" \
  --ostype l26 \
  --machine q35 \
  --bios ovmf \
  --efidisk0 "${STORAGE}:1,efitype=4m,pre-enrolled-keys=0" \
  --cpu host \
  --cores "$CORES" \
  --memory "$MEMORY_MB" \
  --balloon 0 \
  --scsihw virtio-scsi-single \
  --scsi0 "${STORAGE}:0,import-from=${WORKDIR}/${IMG_NAME},discard=on,ssd=1,iothread=1" \
  --boot order=scsi0 \
  --net0 "virtio=${HAOS_MAC},bridge=${BRIDGE}" \
  "${usb_args[@]}" \
  --agent enabled=1 \
  --tablet 0 \
  --onboot 1 \
  --startup order=1

qm disk resize "$VMID" scsi0 "$DISK_SIZE"

echo ">> Done. VM $VMID created, not started."
qm config "$VMID"
