#!/usr/bin/env bash
# Pre-commit hook: fail if any *.sops.yaml file is not sops-encrypted.
set -euo pipefail
rc=0
for f in "$@"; do
  if ! grep -q '^sops:' "$f"; then
    echo "NOT ENCRYPTED: $f  (fix: sops -e -i $f)"
    rc=1
  fi
done
exit "$rc"
