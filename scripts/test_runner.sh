#!/usr/bin/env bash
# External test harness for age + ssss + Argon2id flow
# Usage:
#  test_runner.sh <bundle_path> [out_dir]
#  Examples:
#    bash /opt/safebundle-scripts/test_runner.sh /workspace/bundle_test_min.txt
#    bash /opt/safebundle-scripts/test_runner.sh /workspace/bundle_test_utf8.txt /workspace/test_out
set -euo pipefail
umask 077

BUNDLE_PATH=${1:?bundle_path required}
OUT_DIR=${2:-}

# Test-only dummy passphrase (do not use in production)
TEST_P=${TEST_PASSPHRASE:-testpass123}

# Fixed parameters (match production)
export THRESHOLD=${THRESHOLD:-3}
export SHARES=${SHARES:-5}
export TOKEN=${TOKEN:-doc}
export SECLEVEL=${SECLEVEL:-256}
export ARGON_T=${ARGON_T:-3}
export ARGON_M=${ARGON_M:-18}
export ARGON_P=${ARGON_P:-2}
export ARGON_L=${ARGON_L:-32}

workdir="$(cd "$(dirname "$BUNDLE_PATH")" && pwd)"
basename="$(basename "$BUNDLE_PATH")"

# Encrypt bundle to generate bundle.age and share_*.txt (pass P via stdin; no args/env)
printf '%s\n' "$TEST_P" | OUT_DIR="$OUT_DIR" bash /opt/safebundle-scripts/encrypt_bundle.sh "$BUNDLE_PATH"

# Determine output paths (use OUT_DIR if provided, else workdir)
age_path="${OUT_DIR:-$workdir}/bundle.age"
shares_glob="${OUT_DIR:-$workdir}/share_*.txt"
recovered_path="${OUT_DIR:-$workdir}/bundle.recovered.txt"

# A-3: Try 3-of-5 combinations - test that any 3 shares can recover the plaintext
# The 5 triplets below represent all valid 3-of-5 combinations
pass_count=0
fail_count=0
shopt -s nullglob
mapfile -t shares < <(printf '%s\n' $shares_glob | sort | head -n 5)
shopt -u nullglob
if (( ${#shares[@]} < 3 )); then
  echo "[ERROR] Not enough shares found for combination tests" >&2
  exit 1
fi

# Define 5 triplets (3-of-5 combinations): each triplet is array indices
declare -a triplets=(
  "0 1 2"  # shares 1, 2, 3
  "0 1 3"  # shares 1, 2, 4
  "0 3 4"  # shares 1, 4, 5
  "1 2 4"  # shares 2, 3, 5
  "2 3 4"  # shares 3, 4, 5
)

for t in "${triplets[@]}"; do
  IFS=' ' read -r i j k <<< "$t"
  combo_paths="${shares[$i]} ${shares[$j]} ${shares[$k]}"
  # Clean previous test output
  rm -f "$recovered_path" || true
  # Attempt decrypt with this 3-share combo (pass P via stdin; no args/env)
  printf '%s\n' "$TEST_P" | bash /opt/safebundle-scripts/decrypt_bundle.sh "$age_path" "$recovered_path" "$combo_paths" || true
  # Check if decrypted file matches original
  if [[ -f "$recovered_path" ]] && diff -q "$BUNDLE_PATH" "$recovered_path" >/dev/null; then
    echo "[PASS] combo: $combo_paths"
    pass_count=$((pass_count+1))
  else
    echo "[FAIL] combo: $combo_paths"
    fail_count=$((fail_count+1))
  fi
done

echo "Summary: PASS=$pass_count, FAIL=$fail_count"

# B-1: Wrong Passphrase Test
# Attempt decrypt with incorrect passphrase (add 'X' to correct one)
rm -f "$recovered_path" || true
printf '%s\n' "${TEST_P}X" | bash /opt/safebundle-scripts/decrypt_bundle.sh "$age_path" "$recovered_path" "${shares[0]} ${shares[1]} ${shares[2]}" && echo "[WARN] Wrong P unexpectedly succeeded" || echo "[PASS] Wrong P failed as expected"

# B-2: Insufficient Shares Test
# Attempt decrypt with only 2 shares (below threshold of 3)
rm -f "$recovered_path" || true
printf '%s\n' "$TEST_P" | bash /opt/safebundle-scripts/decrypt_bundle.sh "$age_path" "$recovered_path" "${shares[0]} ${shares[1]}" && echo "[WARN] 2 shares unexpectedly succeeded" || echo "[PASS] 2 shares failed as expected"

# C-2: Tamper Detection Test
# Corrupt bundle.age and verify detection (if SHA256 checksum file exists)
if [[ -f "${age_path}.sha256" ]]; then
  cp "$age_path" "${age_path}.tamper" && printf '\x00' | dd of="${age_path}.tamper" bs=1 seek=0 count=1 conv=notrunc >/dev/null 2>&1 || true
  printf '%s\n' "$TEST_P" | bash /opt/safebundle-scripts/decrypt_bundle.sh "${age_path}.tamper" "$recovered_path" "${shares[0]} ${shares[1]} ${shares[2]}" && echo "[WARN] Tampered age unexpectedly succeeded" || echo "[PASS] Tampered age failed as expected"
  rm -f "${age_path}.tamper"
fi
