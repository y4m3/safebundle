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
ARGON_M_EXP=${ARGON_M_EXP:-${ARGON_M:-18}}   # exponent for 2^m KiB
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

# 1) Generate random key K (hex)
K_HEX="$(openssl rand -hex 32)"

# 2) Split K via ssss (hex mode) - output to temp file
TMP_SHARES="$(mktemp)"
PASSFILE=""
EXPECT_SCRIPT=""
cleanup() {
  rm -f "$TMP_SHARES"
  [[ -n "$PASSFILE" ]] && rm -f "$PASSFILE"
  [[ -n "$EXPECT_SCRIPT" ]] && rm -f "$EXPECT_SCRIPT"
}
trap cleanup EXIT
printf '%s\n' "$K_HEX" | ssss-split -t "$THRESHOLD" -n "$SHARES" -w "$TOKEN" -s "$SECLEVEL" -x -q > "$TMP_SHARES"

# 3) Read passphrase P (memorized secret)
if [[ -n "${P_INPUT:-}" ]]; then
  P="$P_INPUT"
else
  # 1) Prefer stdin if data is available (automation-safe; no args/env)
  if [[ ! -t 0 ]]; then
    IFS= read -r P || true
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
D_ENC="$(printf '%s' "$P" | argon2 "$K_HEX" -id -t "$ARGON_T" -m "$ARGON_M_EXP" -p "$ARGON_P" -l "$ARGON_L" -e | tr -d '\n')"
unset P

# 5) Encrypt bundle via age using expect to feed D_ENC twice
PASSFILE="$(mktemp)"
EXPECT_SCRIPT="$(mktemp)"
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
  -re {(?i).*passphrase.*:} { send -- "$pass\r" }
}
expect {
  -re {(?i).*confirm.*passphrase.*:} { send -- "$pass\r" }
  eof
}
expect eof
EOS

PASSFILE="$PASSFILE" INFILE="$BUNDLE_TXT" OUTFILE="$OUT_AGE" expect -f "$EXPECT_SCRIPT"

# 6) Write checksum
sha256sum "$OUT_AGE" > "$OUT_SHA"

# 7) Save parameters JSON (no secrets stored)
PARAMS_FILE_JSON="$BUNDLE_DIR/bundle.params.json"
cat > "$PARAMS_FILE_JSON" <<PARAMS
{
  "version": 1,
  "ssss": {
    "threshold": ${THRESHOLD},
    "shares": ${SHARES},
    "token": "${TOKEN}",
    "hex_mode": true,
    "seclevel_bits": ${SECLEVEL}
  },
  "argon2": {
    "type": "argon2id",
    "t": ${ARGON_T},
    "m_exp": ${ARGON_M_EXP},
    "p": ${ARGON_P},
    "l": ${ARGON_L}
  },
  "meta": {
    "source_basename": "${BUNDLE_BASE}"
  }
}
PARAMS

# 8) Fan-out shares to separate files
idx=1
share_count=0
while IFS= read -r line; do
  share_file="$BUNDLE_DIR/share_${idx}.txt"
  printf '%s\n' "$line" > "$share_file"
  chmod 600 "$share_file"
  idx=$((idx+1))
  share_count=$((share_count+1))
done < "$TMP_SHARES"

chmod 600 "$OUT_AGE" "$OUT_SHA" "$PARAMS_FILE_JSON"

echo "Created:"
echo "  $OUT_AGE"
echo "  $OUT_SHA"
echo "  $PARAMS_FILE_JSON"
echo "  share_*.txt (${share_count} files)"
echo "Done."
