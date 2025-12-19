# Operational Guide — Decrypt (Recover Bundle)

This guide explains how to recover the plaintext using any 3 shares and your memorized passphrase P.

## Prerequisites

- Docker environment is up: `docker-compose up -d`
- You have collected:
    - `bundle.age` and `bundle.age.sha256`
    - Any 3 of the `share_*.txt` files
    - Your passphrase P (memorized)

## Using Makefile (Recommended)

Recover with `make decrypt`. If you omit `P`, the script securely prompts inside the container.

```bash
# Assemble inputs under workspace/recovery_restore on host
mkdir -p workspace/recovery_restore
cp path/to/bundle.age workspace/recovery_restore/
cp path/to/bundle.age.sha256 workspace/recovery_restore/  # optional but recommended
cp path/to/share_1.txt workspace/recovery_restore/
cp path/to/share_3.txt workspace/recovery_restore/
cp path/to/share_5.txt workspace/recovery_restore/

# Run decryption via Makefile target
make decrypt D_AGE=/workspace/recovery_restore/bundle.age \
             D_SHARES="/workspace/recovery_restore/share_*.txt" \
             D_OUT=/workspace/recovery_restore/bundle.recovered.txt

# Optional (automation only; consider risks of shell history/exposure):
# make decrypt D_AGE=/workspace/recovery_restore/bundle.age \
#              D_SHARES="/workspace/recovery_restore/share_*.txt" \
#              D_OUT=/workspace/recovery_restore/bundle.recovered.txt \
#              P="correct horse battery staple"
```

Variables:

- `D_AGE`: encrypted file path (default: `/workspace/bundle.age`)
- `D_SHARES`: shares glob (default: `/workspace/share_*.txt`)
- `D_OUT`: recovered plaintext output (default: `/workspace/bundle.recovered.txt`)
- `P`: memorized passphrase (optional; if omitted, you will be prompted)

Security note:

- Prefer interactive prompt (omit `P`) when manually recovering.
- Passing `P` inline can leak via shell history or command inspection; use only in controlled automation.

## Secure Passphrase Handling

- The script reads P from stdin when non-interactive; otherwise it prompts on the TTY (fallback to `/dev/tty` if needed).
- If no safe input method is available, the script aborts rather than accepting P via insecure channels.
- P is cleared from shell variables immediately after key derivation.

## Recommended Layout

Put all required inputs under a single directory (e.g., `/workspace/recovery_restore`).

```bash
# Example: assemble inputs on host, then enter container
mkdir -p workspace/recovery_restore
cp path/to/bundle.age workspace/recovery_restore/
cp path/to/bundle.age.sha256 workspace/recovery_restore/
cp path/to/share_1.txt workspace/recovery_restore/
cp path/to/share_3.txt workspace/recovery_restore/
cp path/to/share_5.txt workspace/recovery_restore/

# Recover inside container (will prompt for passphrase P)
docker compose exec safebundle bash -lc '
  cd /workspace/recovery_restore
  bash /opt/safebundle-scripts/decrypt_bundle.sh \
    /workspace/recovery_restore/bundle.age \
    /workspace/recovery_restore/bundle.recovered.txt \
    "/workspace/recovery_restore/share_*.txt"
'
```

The script will:

- Verify checksum (`bundle.age.sha256`) — required for tamper detection
- Auto-load parameters from `bundle.params.json` if present (recommended to store alongside `bundle.age`)
- Reconstruct the key from the first 3 valid shares found
- Prompt for (or read) P, derive the decryption key, and write `bundle.recovered.txt`

## Outputs

- `bundle.recovered.txt` — the recovered plaintext. Handle with extreme care.

## Tips & Variations

```bash
# If you are already in that directory, defaults work (will prompt for P):
docker compose exec safebundle bash -lc '
  cd /workspace/recovery_restore
  bash /opt/safebundle-scripts/decrypt_bundle.sh
'

# Explicit Argon2/threshold parameters must match encryption time (defaults already do):
docker compose exec safebundle bash -lc '
  cd /workspace/recovery_restore
  THRESHOLD=3 ARGON_T=3 ARGON_M_EXP=18 ARGON_P=2 ARGON_L=32 \
  bash /opt/safebundle-scripts/decrypt_bundle.sh
'
```

## Post-Recovery Checklist

- [ ] Move `bundle.recovered.txt` to a secure storage (or read and securely delete)
- [ ] Ensure residual files in `/workspace/recovery_restore` are cleaned if no longer needed
- [ ] Never store P in any file or notes
