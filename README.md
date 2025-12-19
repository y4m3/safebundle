# safebundle - Secure Recovery System

Emergency recovery with age + ssss (3-of-5) + Argon2id. Memorize one passphrase, distribute 5 shares, and recover with any 3.

## What You Do (Main Tasks)

1. **Encrypt & split** your secret bundle (creates bundle.age, share_*.txt, bundle.params.json, checksum).
2. **Recover** with any 3 shares + your passphrase.

The shortest steps are below. Detailed procedures and options are in the docs/ directory.

## Quick Start

### Prerequisites (one time)

- Docker / Docker Compose available
- `make` available

```bash
docker compose up -d   # start container
make verify            # check required tools inside container
```

### Encrypt (main task)

```bash
printf "...your recovery info...\n" > workspace/bundle.txt
make encrypt E_IN=/workspace/bundle.txt E_OUT=/workspace/recovery
# Outputs: bundle.age, bundle.age.sha256, share_1.txt..share_5.txt, bundle.params.json
```

Distribute `share_*.txt` to 5 distinct locations. Keep `bundle.age` + `bundle.age.sha256` + `bundle.params.json` together.

### Recover (main task)

```bash
make decrypt \
  D_AGE=/workspace/recovery_restore/bundle.age \
  D_SHARES="/workspace/recovery_restore/share_*.txt" \
  D_OUT=/workspace/recovery_restore/bundle.recovered.txt
# Needs: any 3 shares, your passphrase, bundle.age.sha256 (required), bundle.params.json (recommended)
```

### Sanity checks

```bash
make test          # run built-in test harness
make verify-bundle V_AGE=/workspace/recovery_restore/bundle.age V_SHARES="/workspace/recovery_restore/share_*.txt"
make clean         # remove generated artifacts under /workspace
docker compose down
```

## What gets produced

- bundle.age — ciphertext (safe to store/share)
- bundle.age.sha256 — required checksum for tamper detection
- share_1.txt .. share_5.txt — secret shares (need any 3)
- bundle.params.json — non-secret parameters; keep alongside bundle.age

## Security reminders

- Never write passphrase P to disk; prefer prompt/stdin. Avoid args/env except controlled automation.
- Shares alone are useless; 3+ shares reconstruct the key. Distribute across distinct services/people.
- Keep bundle.age.sha256 with bundle.age; recovery fails without checksum.
- bundle.params.json is non-secret but needed for smooth recovery.

## Where to find details

- Docker lifecycle / mounting: [docs/DOCKER_USAGE.md](docs/DOCKER_USAGE.md)
- Encrypt procedure (checklists, variations, ARGON_M_EXP): [docs/ENCRYPT_GUIDE.md](docs/ENCRYPT_GUIDE.md)
- Decrypt procedure (recovery tips): [docs/DECRYPT_GUIDE.md](docs/DECRYPT_GUIDE.md)
- Tests and coverage: [docs/TEST_PROCEDURES.md](docs/TEST_PROCEDURES.md)

## Repository layout (reference)

```txt
.
├── Dockerfile
├── docker-compose.yml
├── Makefile
├── README.md
├── docs/
│   ├── DOCKER_USAGE.md
│   ├── ENCRYPT_GUIDE.md
│   ├── DECRYPT_GUIDE.md
│   └── TEST_PROCEDURES.md
├── scripts/
│   ├── encrypt_bundle.sh
│   ├── decrypt_bundle.sh
│   ├── verify_bundle.sh
│   ├── test_runner.sh
│   └── verify_tools.sh
├── test/
│   ├── bundle_test_min.txt
│   └── bundle_test_utf8.txt
└── workspace/
    └── .gitkeep
```
