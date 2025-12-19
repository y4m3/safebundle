#!/usr/bin/env bash
# Verify that a bundle.age can be decrypted with given shares and passphrase
set -euo pipefail
umask 077

IN_AGE=${1:?usage: verify_bundle.sh <bundle.age> <shares_glob>}
SHARES_GLOB=${2:?usage: verify_bundle.sh <bundle.age> <shares_glob>}

OUT_TMP="$(mktemp)"
cleanup(){ rm -f "$OUT_TMP"; }
trap cleanup EXIT

if [[ ! -f "$IN_AGE" ]]; then
  echo "[ERROR] age file not found: $IN_AGE" >&2
  exit 1
fi

# Require checksum
if [[ ! -f "${IN_AGE}.sha256" ]]; then
  echo "[ERROR] Checksum file ${IN_AGE}.sha256 not found (required)" >&2
  exit 1
fi
sha256sum -c "${IN_AGE}.sha256" >/dev/null

# Attempt decrypt (reads P from stdin or prompts)
if bash "$(dirname "$0")/decrypt_bundle.sh" "$IN_AGE" "$OUT_TMP" "$SHARES_GLOB"; then
  echo "[OK] Decrypt verified"
  exit 0
else
  echo "[FAIL] Decrypt failed" >&2
  exit 1
fi
