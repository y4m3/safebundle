# Test Procedures

This document describes the automated test suite for the safebundle recovery system.

## Test Architecture

Tests are executed via `test_runner.sh`, which performs comprehensive validation of encryption/decryption flows, error handling, and security properties.

### Quick Test (Default)

```bash
make up        # Start container
make verify    # Optional: check tool availability inside container
make test      # Run default test with test/bundle_test_min.txt
make clean     # Remove generated artifacts
make down      # Stop container
```

### Custom Test

```bash
make test BUNDLE=/opt/test/bundle_test_utf8.txt OUT=/workspace/custom_output
```

## Test Cases

### A. Normal Cases (Positive Tests)

#### A-1/A-2: Round-Trip Tests (ASCII & UTF-8)

`test_runner.sh` runs the **same test flow** for both inputs:

- **A-1 (ASCII)**: `make test` → uses `test/bundle_test_min.txt`
- **A-2 (UTF-8)**: `make test BUNDLE=/opt/test/bundle_test_utf8.txt P="あおいぬうみえきおにかさきくくもけむりこえさかなしろ"`

Both execute:

1. Encrypt bundle.txt → generate `bundle.age` and 5 shares
2. Run 5 triple combinations (A-3)
3. Verify each combination recovers the plaintext

**Expected**: `Summary: PASS=5, FAIL=0` for both

#### A-3: 3-of-5 Combinations

- **What**: Verify any 3 shares from the 5 generated can recover the key
- **Combinations tested**: (1,2,3), (1,2,4), (1,4,5), (2,3,5), (3,4,5)
- **Validation method**: `diff -q $BUNDLE_PATH $bundle.recovered.txt` (output suppressed)
- **Expected**: All 5 combinations decrypt and diff passes
- **Output**: `Summary: PASS=5, FAIL=0`

### B. Failure Cases (Negative Tests)

#### B-1: Wrong Passphrase

- **What**: Decrypt with incorrect passphrase
- **Method**: Append 'X' to correct passphrase, attempt decrypt
- **Validation**: Exit code of `decrypt_bundle.sh` (expect non-zero)
- **Expected**: age unable to decrypt (incorrect D value)
- **Output**: `[PASS] Wrong P failed as expected`
- **Note**: `bundle.recovered.txt` is not created (cleaned before attempt)

#### B-2: Insufficient Shares

- **What**: Decrypt with only 2 shares (below threshold of 3)
- **Method**: Provide 2 share files to `decrypt_bundle.sh`
- **Validation**: Exit code of `decrypt_bundle.sh` (expect non-zero)
- **Expected**: ssss-combine fails with insufficient shares error
- **Output**: `[PASS] 2 shares failed as expected`
- **Note**: Exit code is checked via `||` in bash

### C. Tamper Detection

#### C-2: Corrupted Ciphertext

- **What**: Detect if bundle.age has been modified
- **Method**: Overwrite first byte of bundle.age to `\x00` (using `dd`)
- **Validation**: Exit code of `decrypt_bundle.sh` on corrupted file
- **Expected**: SHA256 check within `decrypt_bundle.sh` fails, OR age decryption fails
- **Output**: `[PASS] Tampered age failed as expected`
- **Note**: SHA256 verification is performed **inside decrypt_bundle.sh**, not by test_runner.sh
- **Responsibility**: `decrypt_bundle.sh` must validate checksum if `.sha256` file exists

## Test Coverage Summary

| Category | Test Cases | Validation | Responsibility |
|----------|-----------|-------------|-----------------|
| **Normal** | A-1/A-2 (round-trip), A-3 (5 combos) | diff match + exit code 0 | test_runner.sh |
| **Failure** | B-1 (wrong P), B-2 (2-of-5) | exit code nonzero | decrypt_bundle.sh |
| **Tamper** | C-2 (1-byte flip) | exit code nonzero | decrypt_bundle.sh (sha256 check) |

## Parameters

All tests use fixed parameters matching production defaults:

```bash
THRESHOLD=3        # Require 3-of-5 shares
SHARES=5           # Generate 5 shares
TOKEN=doc          # ssss token (for share labeling)
SECLEVEL=256       # ssss bit security level
ARGON_T=3          # Argon2id iterations
ARGON_M=18         # Argon2id memory (2^18 KiB = 256 MiB)
ARGON_P=2          # Argon2id parallelism
ARGON_L=32         # Argon2id output (32 bytes)
```

These can be overridden via environment variables:

```bash
THRESHOLD=2 SHARES=3 make test
```

## Interpretation

### Successful Test Run

```txt
Summary: PASS=5, FAIL=0
[PASS] Wrong P failed as expected
[PASS] 2 shares failed as expected
[PASS] Tampered age failed as expected
```

All 5 normal combinations passed, all failure cases behaved as expected.

### Failed Test Run

If any test outputs `[FAIL]`:

1. Check bundle.txt integrity (newlines, encoding)
2. Verify passphrase was entered correctly
3. Confirm all required tools are installed (`bash scripts/verify_tools.sh`)
4. Check container memory allocation (Argon2id needs ~256MiB)

## Optional Future Test Cases

Not yet implemented, but candidates for coverage expansion:

- **B-3**: Corrupted share (1 character missing)
- **B-4**: Duplicate shares (same share listed 3 times)
- **B-5**: Argon2 parameter mismatch (m/t/p changed)
- **D-1**: Passphrase with trailing whitespace
- **D-2**: Share files with CRLF line endings
- **Large file**: Bundle > 10MB (performance)

## Test Output Location

Generated artifacts are placed in:

- `$OUT_DIR/bundle.age` - Encrypted bundle
- `$OUT_DIR/share_1.txt` through `$OUT_DIR/share_5.txt` - Key shares
- `$OUT_DIR/bundle.recovered.txt` - Decrypted plaintext
- `$OUT_DIR/bundle.params` - Parameter file

**Note**: If `OUT_DIR` is not specified, artifacts are created in the same directory as the input bundle file.

Use `make clean` to remove all test artifacts:

```bash
make clean
```

## Implementation Notes

### Responsibility Separation

- **test_runner.sh**: Orchestrates test flow, validates exit codes and diff output
    - Executes encrypt and decrypt operations
    - Compares plaintext round-trip (A-3)
    - Checks exit codes for failure cases (B-1, B-2, C-2)

- **encrypt_bundle.sh**: Generates cryptographic artifacts
    - Must create `bundle.age` and `bundle.age.sha256`
    - Must split key into 5 shares

- **decrypt_bundle.sh**: Recovers plaintext and performs integrity checks
    - **Must validate SHA256 checksum** if `.sha256` file exists (responsible for C-2 detection)
    - Returns non-zero exit code on validation failure or decryption error

### Validation Method

Tests use **exit codes** to determine pass/fail for failure cases:

```bash
P_INPUT="wrong" bash decrypt_bundle.sh ... || echo "[PASS] Expected failure"
```

This means:

- Non-zero exit code → test passes (expected failure occurred)
- Zero exit code → test fails (expected failure did not occur)

### Test Output Validation

**A-3 (Normal cases)**: Uses `diff -q` to silently compare files (no output on match, exit code 0)

**B-1/B-2/C-2 (Failure cases)**: Relies on exit code via `||` operator

- Exit code `0` = unexpected success (test fails)
- Exit code non-zero = expected failure (test passes)

### Current Limitations

1. **A-1/A-2 distinction**: Not separate in test_runner.sh; same flow with different bundle inputs
2. **SHA256 validation**: Fully delegated to `decrypt_bundle.sh` (test_runner.sh does not verify checksums directly)
3. **Plaintext cleanup**: Failure cases don't strictly verify that `bundle.recovered.txt` is absent; relies on exit code
4. **Manual cleanup**: `make clean` must be run manually after tests (not automatic)

### Passphrase Handling in Tests

- The test harness uses a dummy passphrase internally and supplies it via stdin to scripts.
- No passphrase is passed via command-line arguments or environment variables.

### Future Improvements

- Add explicit `--strict` mode to verify `bundle.recovered.txt` absence in failure cases
- Add checksum verification in test_runner.sh for C-2 validation
- Auto-cleanup at test start/end via test_runner.sh option

## Security Notes

- ⚠️ Test data and outputs contain real encryption outputs (but are based on dummy content)
- ⚠️ Passphrase P must match exactly (space-sensitive, no trailing whitespace)
- ⚠️ Share files must not have trailing whitespace or CRLF (can break ssss-combine)
- ⚠️ Always use `make clean` to remove test artifacts before sharing the environment
- ✅ SHA256 checksum validation is performed by `decrypt_bundle.sh`, not by test_runner.sh
- ✅ Exit codes reliably distinguish success from failure cases
