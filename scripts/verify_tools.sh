#!/usr/bin/env bash
set -euo pipefail
umask 077

REQUIRED=(age ssss-split ssss-combine argon2 expect openssl sha256sum jq)

fail() {
  echo "[ERROR] $1" >&2
  exit 1
}

for cmd in "${REQUIRED[@]}"; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    fail "Missing tool: $cmd"
  fi
  case "$cmd" in
    age)            "$cmd" --version || true ;;
    ssss-split)     "$cmd" -h | head -n 1 || true ;;
    ssss-combine)   "$cmd" -h | head -n 1 || true ;;
    argon2)         "$cmd" -h | head -n 1 || true ;;
    expect)         "$cmd" -version | head -n 1 || true ;;
    openssl)        "$cmd" version || true ;;
    sha256sum)      echo "sha256sum available" ;;
    jq)             "$cmd" --version | head -n 1 || true ;;
    *)              "$cmd" --version || true ;;
  esac
done

echo "All required tools are available."
