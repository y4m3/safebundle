#!/usr/bin/env bash
# Decrypt bundle.age using shares and passphrase P.
set -euo pipefail
umask 077

IN_AGE="${1:-bundle.age}"
OUT_TXT="${2:-bundle.recovered.txt}"
SHARES_GLOB="${3:-share_*.txt}"

# Parameters must match encryption
THRESHOLD=${THRESHOLD:-3}
TOKEN=${TOKEN:-doc}
ARGON_T=${ARGON_T:-3}
ARGON_M_EXP=${ARGON_M_EXP:-${ARGON_M:-18}}
ARGON_P=${ARGON_P:-2}
ARGON_L=${ARGON_L:-32}

if [[ ! -f "$IN_AGE" ]]; then
  echo "[ERROR] age file not found: $IN_AGE" >&2
  exit 1
fi

# Load parameters from bundle.params.json if present
PARAMS_FILE_JSON="${IN_AGE%.age}.params.json"
if [[ -f "$PARAMS_FILE_JSON" ]]; then
  THRESHOLD=$(jq -r '.ssss.threshold // empty' "$PARAMS_FILE_JSON" 2>/dev/null || echo "$THRESHOLD")
  TOKEN=$(jq -r '.ssss.token // empty' "$PARAMS_FILE_JSON" 2>/dev/null || echo "$TOKEN")
  ARGON_T=$(jq -r '.argon2.t // empty' "$PARAMS_FILE_JSON" 2>/dev/null || echo "$ARGON_T")
  ARGON_M_EXP=$(jq -r '.argon2.m_exp // empty' "$PARAMS_FILE_JSON" 2>/dev/null || echo "$ARGON_M_EXP")
  ARGON_P=$(jq -r '.argon2.p // empty' "$PARAMS_FILE_JSON" 2>/dev/null || echo "$ARGON_P")
  ARGON_L=$(jq -r '.argon2.l // empty' "$PARAMS_FILE_JSON" 2>/dev/null || echo "$ARGON_L")
  echo "[INFO] Loaded parameters from $PARAMS_FILE_JSON" >&2
else
  echo "[WARN] bundle.params.json not found; using default parameters" >&2
fi

# Collect shares (robust globbing, no ls)
TMP_SHARES="$(mktemp)"
PASSFILE=""
EXPECT_SCRIPT=""
cleanup() {
  rm -f "$TMP_SHARES"
  [[ -n "$PASSFILE" ]] && rm -f "$PASSFILE"
  [[ -n "$EXPECT_SCRIPT" ]] && rm -f "$EXPECT_SCRIPT"
}
trap cleanup EXIT

: > "$TMP_SHARES"
shopt -s nullglob
mapfile -t _shares < <(printf '%s\n' $SHARES_GLOB | sort)
shopt -u nullglob

found=0
for f in "${_shares[@]}"; do
  [[ -f "$f" ]] || continue
  cat "$f" >> "$TMP_SHARES"
  found=$((found+1))
  (( found >= THRESHOLD )) && break
done

if (( found < THRESHOLD )); then
  echo "[ERROR] Not enough shares found (have $found, need $THRESHOLD)" >&2
  exit 1
fi

# Validate share file contents (basic format/token check)
invalid=0
while IFS= read -r line; do
  if ! [[ "$line" =~ ^${TOKEN}-[0-9]+-[0-9a-f]+$ ]]; then
    echo "[ERROR] Invalid share line format: $line" >&2
    invalid=1
    break
  fi
done < "$TMP_SHARES"
if (( invalid != 0 )); then
  exit 1
fi

# Verify checksum (mandatory)
if [[ ! -f "${IN_AGE}.sha256" ]]; then
  echo "[ERROR] Checksum file ${IN_AGE}.sha256 not found (required for security)" >&2
  exit 1
fi
sha256sum -c "${IN_AGE}.sha256"

# Reconstruct K (ssss-combine outputs to stderr in -q mode, so use 2>&1)
TMP_KEY="$(mktemp)"
if ! ssss-combine -t "$THRESHOLD" -w "$TOKEN" -x -q < "$TMP_SHARES" > "$TMP_KEY" 2>&1; then
  rm -f "$TMP_KEY"
  echo "[ERROR] ssss-combine failed" >&2
  exit 1
fi
K_HEX="$(tr -d '\r\n' < "$TMP_KEY")"
rm -f "$TMP_KEY"
if [[ -z "$K_HEX" ]]; then
  echo "[ERROR] Failed to reconstruct key (K_HEX is empty)" >&2
  exit 1
fi
# Validate K_HEX is 64-char hex
if ! [[ "$K_HEX" =~ ^[0-9a-f]{64}$ ]]; then
  echo "[ERROR] Reconstructed key is not valid 64-char hex: $K_HEX" >&2
  exit 1
fi

# Read passphrase P (non-interactive supported via P_INPUT)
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
    echo "[ERROR] No passphrase provided via stdin or TTY. Run interactively (e.g., 'docker compose exec -it ...') or use 'make decrypt' from a terminal." >&2
    exit 1
  fi
fi

# Derive D
D_ENC="$(printf '%s' "$P" | argon2 "$K_HEX" -id -t "$ARGON_T" -m "$ARGON_M_EXP" -p "$ARGON_P" -l "$ARGON_L" -e | tr -d '\n')"
unset P
unset K_HEX
if [[ -z "$D_ENC" ]]; then
  echo "[ERROR] Derived passphrase is empty" >&2
  exit 1
fi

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

if {[catch {spawn age --decrypt -o $outfile $infile} err]} {
  puts stderr "[ERROR] Failed to spawn age: $err"
  exit 1
}

expect {
  -re {(?i).*passphrase.*:} { send -- "$pass\r" }
  eof {}
}
catch { expect eof }
set result [wait]
set exit_status [lindex $result 3]
if { $exit_status != 0 } {
  exit $exit_status
}
EOS

PASSFILE="$PASSFILE" INFILE="$IN_AGE" OUTFILE="$OUT_TXT" expect -f "$EXPECT_SCRIPT"
rm -f "$EXPECT_SCRIPT" "$PASSFILE"

if [[ -f "$OUT_TXT" ]]; then
  chmod 600 "$OUT_TXT"
  echo "Recovered: $OUT_TXT"
else
  echo "[ERROR] Decryption failed; output file not created" >&2
  exit 1
fi
