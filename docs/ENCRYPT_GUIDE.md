# Operational Guide — Encrypt (Create Bundle)

This guide explains how to prepare your plaintext bundle, encrypt it, and distribute shares safely.

## Prerequisites

- Docker environment is up: `docker-compose up -d`
- You have a plaintext file with recovery information (e.g., `/workspace/bundle.txt` inside the container)

## Using Makefile (Recommended)

Simplify with `make encrypt`. If you omit `P`, the script securely prompts inside the container.

```bash
# Start environment
docker compose up -d

# Encrypt via Makefile target
make encrypt E_IN=/workspace/bundle.txt \
            E_OUT=/workspace/recovery_2025-12

# Optional (automation only; consider risks of shell history/exposure):
# make encrypt E_IN=/workspace/bundle.txt P="correct horse battery staple" E_OUT=/workspace/recovery_2025-12
```

Variables:

- `E_IN`: plaintext input (default: `/workspace/bundle.txt`)
- `P`: memorized passphrase (optional; if omitted, you will be prompted)
- `E_OUT`: output directory (default: `/workspace/recovery_out`)

Security note:

- Prefer interactive prompt (omit `P`) for human operation.
- Passing `P` inline can leak via shell history or command inspection; use only in controlled automation.

## Secure Passphrase Handling

- The script reads P from stdin when non-interactive; otherwise it prompts on the TTY (fallback to `/dev/tty` if needed).
- If no safe input method is available, the script aborts rather than accepting P via insecure channels.
- P is cleared from shell variables immediately after deriving the key.

## What Gets Produced

- `bundle.age` — Encrypted ciphertext (safe to store/share)
- `bundle.age.sha256` — SHA256 checksum (required for tamper detection during recovery)
- `share_1.txt` ... `share_5.txt` — Secret shares (3 needed to recover)
- `bundle.params.json` — Non-secret parameters for reproducibility (store alongside `bundle.age`)

Notes:

- `shares.all.txt` is no longer generated to avoid risk; do not consolidate shares into a single file.

## Recommended Layout

Place your plaintext under `/workspace` (mounted from `./workspace` on host). Use a dedicated output directory so artifacts are grouped and easy to handle.

```bash
# Inside container (recommended; will prompt for passphrase P)
docker compose exec safebundle bash -lc '
  mkdir -p /workspace/recovery_2025-12
  printf "...your recovery info...\n" > /workspace/bundle.txt
  OUT_DIR="/workspace/recovery_2025-12" \
  bash /opt/safebundle-scripts/encrypt_bundle.sh /workspace/bundle.txt
'
```

Notes:

- `OUT_DIR` controls where artifacts are written. If omitted, files are created next to the input bundle.
- You can adjust parameters via env vars (e.g., `THRESHOLD=3`, `SHARES=5`). Defaults match project settings.
- Argon2 memory cost uses `ARGON_M_EXP` (exponent): memory = `2^ARGON_M_EXP` KiB. Example: `ARGON_M_EXP=18` → 256 MiB.

## After Encryption — What To Do

1. Distribute the five share files (`share_1.txt` ... `share_5.txt`) to different services/locations.
   - Never place 3 or more shares in a single service or person.
   - Example distribution: cloud A, cloud B, USB key, password manager secure notes, printed copy in safe.
2. `bundle.age` and `bundle.age.sha256` can be stored centrally (even publicly). They reveal nothing without both K (from shares) and P.
3. Store `bundle.params.json` alongside `bundle.age` — it contains no secrets, just parameters.

## Quick Checklist

- [ ] Passphrase P chosen (memorized; not written down)
- [ ] `bundle.age` and `.sha256` archived
- [ ] `share_*.txt` distributed to 5 distinct places
- [ ] No plaintext remains in `/workspace` except intentionally kept copies

## Useful Variations

```bash
# Change threshold/shares (example: 2-of-3)
docker compose exec safebundle bash -lc '
  THRESHOLD=2 SHARES=3 
  P_INPUT="my passphrase" 
  OUT_DIR="/workspace/recovery_small" 
  ARGON_T=3 ARGON_M_EXP=18 ARGON_P=2 ARGON_L=32 
  bash /opt/safebundle-scripts/encrypt_bundle.sh /workspace/bundle.txt
'
```
