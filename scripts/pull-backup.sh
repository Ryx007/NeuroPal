#!/usr/bin/env bash
# Copy the VPS's nightly MongoDB dumps to this Mac (an off-server copy).
#   NEUROPAL_VPS=root@<address> scripts/pull-backup.sh [destination]
#   default destination: ~/NeuroPal-backups
set -euo pipefail
DEST="${1:-$HOME/NeuroPal-backups}"
HOST="${NEUROPAL_VPS:?set NEUROPAL_VPS=root@<the server's address>}"
KEY="${NEUROPAL_VPS_KEY:-$HOME/.ssh/neuropal_vps}"
mkdir -p "$DEST"
rsync -av -e "ssh -i $KEY -o IdentitiesOnly=yes" "$HOST:/opt/neuropal/deploy/vps/backups/" "$DEST/"
echo "Backups are in $DEST"
