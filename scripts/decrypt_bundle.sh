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
ARGON_M=${ARGON_M:-18}
ARGON_P=${ARGON_P:-2}
ARGON_L=${ARGON_L:-32}

if [[ ! -f "$IN_AGE" ]]; then
  echo "[ERROR] age file not found: $IN_AGE" >&2
  exit 1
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

# Verify checksum if present
if [[ -f "${IN_AGE}.sha256" ]]; then
  sha256sum -c "${IN_AGE}.sha256"
fi

# Reconstruct K (capture stdout only)
K_HEX="$(ssss-combine -t "$THRESHOLD" -w "$TOKEN" -x -q < "$TMP_SHARES" 2>&1 | tr -d '\r\n')"
if [[ -z "$K_HEX" ]]; then
  echo "[ERROR] Failed to reconstruct key (K_HEX is empty)" >&2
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
D_ENC="$(printf '%s' "$P" | argon2 "$K_HEX" -id -t "$ARGON_T" -m "$ARGON_M" -p "$ARGON_P" -l "$ARGON_L" -e | tr -d '\n')"
unset P
unset K_HEX
if [[ -z "$D_ENC" ]]; then
  echo "[ERROR] Derived passphrase is empty" >&2
  exit 1
fi

# Decrypt via age using expect to feed passphrase from file
PASSFILE="$(mktemp)"
chmod 600 "$PASSFILE"
printf '%s' "$D_ENC" > "$PASSFILE"
unset D_ENC

EXPECT_SCRIPT="$(mktemp)"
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
  -re "Enter passphrase.*:" { send -- "$pass\r" }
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
rm -f "$EXPECT_SCRIPT"

if [[ -f "$OUT_TXT" ]]; then
  chmod 600 "$OUT_TXT"
  echo "Recovered: $OUT_TXT"
else
  echo "[ERROR] Decryption failed; output file not created" >&2
  exit 1
fi
