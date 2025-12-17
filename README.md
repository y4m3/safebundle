# safebundle - Secure Recovery System

Emergency recovery system using age + ssss (Shamir's Secret Sharing) + Argon2id

## Overview

A system to securely store critical account recovery information (recovery phrases, 2FA backup codes, etc.) and enable recovery in emergency situations.

### Design Philosophy

1. **Encryption Layer**: age encryption of bundle.txt containing recovery information
2. **Secret Sharing Layer**: Split encryption key using 3-of-5 threshold scheme, distributed across multiple services
3. **Memorability**: Only one passphrase P (diceware-equivalent) needs to be memorized

### Security Principles

- ✅ bundle.age (ciphertext) can be publicly shared
- ✅ Individual shares are meaningless alone (requires threshold to reconstruct K)
- ✅ Passphrase P exists only in your memory
- ⚠️ Collecting threshold shares enables key reconstruction (distribution is critical)

## Docker Environment Setup

### 1. Build Docker Environment

```bash
docker compose build
```

### 2. Start Docker Environment

```bash
docker compose up -d
```

### 3. Enter Container

```bash
docker compose exec safebundle bash
```

Or:

```bash
docker exec -it safebundle-crypto bash
```

### 4. Stop and Remove

```bash
# Stop
docker compose down

# Stop + remove volumes (delete data)
docker compose down -v
```

## Directory Structure

```txt
.
├── Dockerfile               # Docker environment definition
├── docker-compose.yml       # Docker Compose configuration
├── Makefile                 # Workflow automation (build, test, clean)
├── README.md                # This file
├── docs/
│   └── DOCKER_USAGE.md      # Detailed Docker usage guide
├── scripts/                 # Core scripts
│   ├── encrypt_bundle.sh    # Encryption with age + Argon2id
│   ├── decrypt_bundle.sh    # Decryption with ssss + age
│   ├── test_runner.sh       # Automated test harness
│   └── verify_tools.sh      # Tool availability check
├── test/                    # Test data files
│   ├── bundle_test_min.txt  # ASCII minimal test data
│   └── bundle_test_utf8.txt # UTF-8 (Japanese) test data
└── workspace/               # Working directory (git-ignored)
    └── .gitkeep             # Directory placeholder
```

## Scripts Overview

The `scripts/` directory contains the core tools for encryption, decryption, and testing:

### Core Scripts

- **encrypt_bundle.sh**: Encrypts bundle.txt with age + Argon2id KDF, splits key via ssss (3-of-5)
    - Input: `bundle.txt` (plaintext recovery information)
    - Output: `bundle.age` (ciphertext), `share_*.txt` (5 shares), `bundle.age.sha256` (checksum)
    - Requires: Passphrase P (via stdin or interactive prompt; `P_INPUT` is supported for automation but discouraged in production)

- **decrypt_bundle.sh**: Decrypts bundle.age using recovered shares + passphrase
    - Input: `bundle.age`, `share_*.txt` (3+ shares), `bundle.age.sha256`
    - Output: `bundle.recovered.txt` (plaintext)
    - Requires: Passphrase P (via stdin or interactive prompt; `P_INPUT` is supported for automation but discouraged in production)

### Helper Scripts

- **test_runner.sh**: Automated test harness with comprehensive test cases
    - Validates: 3-of-5 combinations, wrong passphrase detection, insufficient shares, tamper detection
    - Usage: `bash test_runner.sh /path/to/bundle.txt [output_dir]` (passphrase is supplied internally via stdin during tests)

- **verify_tools.sh**: Sanity check for required tools (age, ssss-split, ssss-combine, argon2, expect, openssl, sha256sum)

### Key Features

All scripts use:

- **age** for file encryption (passphrase-based)
- **ssss** (Shamir's Secret Sharing) for 3-of-5 key distribution
- **Argon2id** for passphrase-based key derivation (memory-hard KDF)
- **expect** for automated tool interaction (passphrase feeding)
- **umask 077** for restrictive file permissions (owner-only access)

## Testing

### Quick Test (Default)

Run comprehensive automated tests with built-in test data:

```bash
make up        # Start container
make verify    # Optional: verify required tools in container
make test      # Run tests (uses test/bundle_test_min.txt)
make clean     # Clean generated artifacts
make down      # Stop container
```

### Custom Test

Test with different data:

```bash
make up
make test BUNDLE=/opt/test/bundle_test_utf8.txt OUT=/workspace/custom_test
make clean
make down
```

### Test Coverage

Tests verify:

- **Normal**: 3-of-5 combinations (5 triplets), UTF-8 support
- **Failure**: Wrong passphrase detection, insufficient shares
- **Tamper**: SHA256 corruption detection

See [docs/TEST_PROCEDURES.md](docs/TEST_PROCEDURES.md) for detailed test case descriptions.

## Next Steps

1. [docs/DOCKER_USAGE.md](docs/DOCKER_USAGE.md) - Detailed Docker usage
2. [docs/ENCRYPT_GUIDE.md](docs/ENCRYPT_GUIDE.md) - Operational guide: encrypt & distribute shares
3. [docs/DECRYPT_GUIDE.md](docs/DECRYPT_GUIDE.md) - Operational guide: recovery procedure
4. Prepare your recovery data (recovery phrases, backup codes, instructions)
5. Prepare share distribution strategy (5 different services)

## Operational Usage (Quick Start)

### Encrypt and Distribute

```bash
# Start environment once
docker compose up -d

# Option A: Makefile target (recommended; will prompt for P)
printf "...your recovery info...\n" > workspace/bundle.txt
make encrypt E_IN=/workspace/bundle.txt \
            E_OUT=/workspace/recovery_2025-12

# Option B: Run script directly inside container (will prompt for P)
docker compose exec safebundle bash -lc '
    printf "...your recovery info...\n" > /workspace/bundle.txt
    OUT_DIR="/workspace/recovery_2025-12" \
    bash /opt/safebundle-scripts/encrypt_bundle.sh /workspace/bundle.txt
'

# Distribute share_*.txt to 5 distinct locations; keep shares.all.txt offline
```

See [docs/ENCRYPT_GUIDE.md](docs/ENCRYPT_GUIDE.md) for checklists and variations.

### Recover (Any 3 Shares + P)

```bash
# Option A: Makefile target (recommended; will prompt for P)
make decrypt D_AGE=/workspace/recovery_restore/bundle.age \
             D_SHARES="/workspace/recovery_restore/share_*.txt" \
             D_OUT=/workspace/recovery_restore/bundle.recovered.txt

# Option B: Run script directly inside container (will prompt for P)
docker compose exec safebundle bash -lc '
    cd /workspace/recovery_restore
    bash /opt/safebundle-scripts/decrypt_bundle.sh
'
```

See [docs/DECRYPT_GUIDE.md](docs/DECRYPT_GUIDE.md) for detailed steps.

## Important Notes

⚠️ **Security Reminders**

- **Never save passphrase P to any file** - Keep it only in memory
- **bundle.age (ciphertext) is safe to share publicly** - It requires both K (from shares) and P to decrypt
- **Distribute shares across different services** - No single service should hold 3 or more shares (3-of-5 threshold)
- **Delete temporary files after work** - Use `make clean` to remove generated artifacts
- **Delete container after completion** - Use `make down` to stop and remove container
