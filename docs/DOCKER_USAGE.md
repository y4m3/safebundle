# Docker Environment Usage

## Basic Operations

### Build and Start Container

```bash
# First time: build image
docker compose build

# Start container (background)
docker compose up -d

# Enter container
docker compose exec safebundle bash
```

### Working Inside Container

When you enter the container you are in `/workspace`, which is mounted to the host `./workspace`, so files persist between runs.

```bash
# Check working directory
pwd
# /workspace

# Verify installed tools
age --version
ssss-split -h | head -n 1
ssss-combine -h | head -n 1
argon2 -h | head -n 1
expect -version
openssl version
```

### Common Commands

```bash
# Check container status
docker compose ps

# View container logs
docker compose logs safebundle

# Stop container
docker compose stop

# Restart container
docker compose restart

# Remove container (data persists)
docker compose down

# Full removal (container + data)
docker compose down -v
rm -rf workspace/*
```

### Verify Tools Inside Container

Confirm required tools are available and print versions:

```bash
make verify
```

## Security Notes

### umask Configuration

Inside the container `umask 077` is set, so created files are readable/writable only by the owner.

```bash
# Check
umask
# 0077
```

### Cleanup After Work

After encryption/decryption, delete temporary files and sensitive data:

```bash
# Inside container
cd /workspace
rm -f bundle.txt shares*.txt *.key .passphrase

# On host (after stopping container)
docker compose down
rm -rf workspace/*.txt workspace/*.key
```

## Troubleshooting

### Tools Not Found

```bash
# Rebuild container
docker compose down
docker compose build --no-cache
docker compose up -d
```

### Volume Mount Issues

```bash
# Check workspace permissions on host
ls -la workspace/

# Check inside container
docker compose exec safebundle ls -la /workspace/
```

### Memory Issues

Argon2id can use significant memory. Adjust memory limits in `docker-compose.yml`:

```yaml
deploy:
  resources:
    limits:
      memory: 1G  # Increase from 512M
```

## Development & Debugging

### Editing Scripts

Scripts in `scripts/` are mounted read-only. To edit:

```bash
# Edit on host side
vim scripts/encrypt_bundle.sh

# Restart container
docker compose restart safebundle
```

### Interactive Shell

```bash
# Start new shell
docker compose exec safebundle bash

# Enter as root user (debug)
docker compose exec -u root safebundle bash
```

## Related Guides

- Operational encryption steps: see [ENCRYPT_GUIDE.md](ENCRYPT_GUIDE.md)
- Recovery procedure: see [DECRYPT_GUIDE.md](DECRYPT_GUIDE.md)
