#!/usr/bin/env bash
# Encrypt bundle.txt with age + Argon2id and split the key via ssss.
set -euo pipefail
umask 077

BUNDLE_TXT="${1:-bundle.txt}"
OUT_DIR="${OUT_DIR:-}"

if [[ ! -f "$BUNDLE_TXT" ]]; then
  echo "[ERROR] bundle file not found: $BUNDLE_TXT" >&2
  exit 1
fi

# Parameters (tune as needed)
THRESHOLD=${THRESHOLD:-3}
SHARES=${SHARES:-5}
TOKEN=${TOKEN:-doc}
SECLEVEL=${SECLEVEL:-256}
ARGON_T=${ARGON_T:-3}
ARGON_M=${ARGON_M:-18}   # 2^18 KiB = 256 MiB
ARGON_P=${ARGON_P:-2}
ARGON_L=${ARGON_L:-32}   # bytes

BUNDLE_DIR="$(cd "$(dirname "$BUNDLE_TXT")" && pwd)"
# Allow overriding output directory for external tests
if [[ -n "$OUT_DIR" ]]; then
  mkdir -p "$OUT_DIR"
  BUNDLE_DIR="$(cd "$OUT_DIR" && pwd)"
fi
BUNDLE_BASE="$(basename "$BUNDLE_TXT")"
OUT_AGE="$BUNDLE_DIR/bundle.age"
OUT_SHA="$OUT_AGE.sha256"
PARAMS_FILE="$BUNDLE_DIR/bundle.params"
SHARES_ALL="$BUNDLE_DIR/shares.all.txt"

# 1) Generate random key K (hex)
K_HEX="$(openssl rand -hex 32)"

# 2) Split K via ssss (hex mode)
printf '%s\n' "$K_HEX" | ssss-split -t "$THRESHOLD" -n "$SHARES" -w "$TOKEN" -s "$SECLEVEL" -x -q > "$SHARES_ALL"

# 3) Read passphrase P (memorized secret)
if [[ -n "${P_INPUT:-}" ]]; then
  P="$P_INPUT"
else
  # 1) Prefer stdin if data is available (automation-safe; no args/env)
  if [[ ! -t 0 ]]; then
    if IFS= read -r -t 0 _has_stdin; then
      IFS= read -r P || true
    fi
  fi
  # 2) Interactive TTY prompt
  if [[ -z "${P:-}" && -t 0 ]]; then
    read -r -s -p "Enter P (memorized passphrase): " P; echo
  # 3) Fallback to controlling TTY
  elif [[ -z "${P:-}" && -r /dev/tty ]]; then
    read -r -s -p "Enter P (memorized passphrase): " P < /dev/tty; echo > /dev/tty || true
  fi
  # 4) If still empty, fail with guidance
  if [[ -z "${P:-}" ]]; then
    echo "[ERROR] No passphrase provided via stdin or TTY. Run interactively (e.g., 'docker compose exec -it ...') or use 'make encrypt' from a terminal." >&2
    exit 1
  fi
fi

# 4) Derive D = Argon2id(P, salt=K_HEX)
D_ENC="$(printf '%s' "$P" | argon2 "$K_HEX" -id -t "$ARGON_T" -m "$ARGON_M" -p "$ARGON_P" -l "$ARGON_L" -e | tr -d '\n')"
unset P

# 5) Encrypt bundle via age using expect to feed D_ENC twice
PASSFILE="$(mktemp)"
EXPECT_SCRIPT="$(mktemp)"
cleanup() { rm -f "$PASSFILE" "$EXPECT_SCRIPT"; }
trap cleanup EXIT
chmod 600 "$PASSFILE"
printf '%s' "$D_ENC" > "$PASSFILE"
unset D_ENC

cat > "$EXPECT_SCRIPT" <<'EOS'
log_user 0
set timeout -1
set passfile $env(PASSFILE)
set infile   $env(INFILE)
set outfile  $env(OUTFILE)

set f [open $passfile r]
set pass [read $f]
close $f

spawn age --encrypt --passphrase -o $outfile $infile
expect {
  -re "Enter passphrase.*:" { send -- "$pass\r" }
}
expect {
  -re "Confirm passphrase.*:" { send -- "$pass\r" }
  eof
}
expect eof
EOS

PASSFILE="$PASSFILE" INFILE="$BUNDLE_TXT" OUTFILE="$OUT_AGE" expect -f "$EXPECT_SCRIPT"

# 6) Write checksum
sha256sum "$OUT_AGE" > "$OUT_SHA"

# 7) Save parameters (no secrets stored)
cat > "$PARAMS_FILE" <<PARAMS
ssss:
  threshold: ${THRESHOLD}
  shares: ${SHARES}
  token: ${TOKEN}
  hex_mode: true
  seclevel_bits: ${SECLEVEL}

argon2:
  type: argon2id
  t: ${ARGON_T}
  m: ${ARGON_M}   # 2^m KiB
  p: ${ARGON_P}
  l: ${ARGON_L}
  salt: K_HEX (secret; reconstructed from shares)

notes:
  - K is never written to disk except via shares
  - Do not store P anywhere
PARAMS

# 8) Fan-out shares to separate files
idx=1
while IFS= read -r line; do
  share_file="$BUNDLE_DIR/share_${idx}.txt"
  printf '%s\n' "$line" > "$share_file"
  chmod 600 "$share_file"
  idx=$((idx+1))
done < "$SHARES_ALL"

chmod 600 "$OUT_AGE" "$OUT_SHA" "$PARAMS_FILE" "$SHARES_ALL"

echo "Created:"
echo "  $OUT_AGE"
echo "  $OUT_SHA"
echo "  $PARAMS_FILE"
echo "  $SHARES_ALL and share_*.txt"
echo "Done."
