COMPOSE = docker compose
SERVICE = safebundle
WORKDIR = /workspace
SCRIPTS = /opt/safebundle-scripts

.PHONY: up down down-clean exec logs shell test encrypt decrypt verify verify-bundle clean

up:
	$(COMPOSE) up -d

down:
	$(COMPOSE) down

# Stop and remove volumes (cleans persisted data)
down-clean:
	$(COMPOSE) down -v

logs:
	$(COMPOSE) logs -f $(SERVICE)

# Open a shell in the container
shell exec:
	$(COMPOSE) exec $(SERVICE) bash

# Run comprehensive test suite with test_runner.sh
# Default: uses /opt/test/bundle_test_min.txt (mounted from host test/ directory)
# Override: make test BUNDLE=/opt/test/bundle_test_utf8.txt OUT=/workspace/test_utf8
# Note: Do NOT use TEST_PASSPHRASE in production; it is for development/testing only
TEST_PASSPHRASE := testpass123
BUNDLE ?= /opt/test/bundle_test_min.txt
OUT ?= $(WORKDIR)/test_out
test:
	$(COMPOSE) exec $(SERVICE) bash -lc 'set -euo pipefail; OUT_DIR="$(OUT)" bash $(SCRIPTS)/test_runner.sh "$(BUNDLE)" "$(OUT)"'

# Encrypt plaintext bundle using age + ssss
# Usage (P omitted = prompt in TTY; recommended):
#   make encrypt E_IN=/workspace/bundle.txt E_OUT=/workspace/recovery_2025-12
# Note: Passing P via args/env is discouraged; prefer interactive prompt or stdin in CI.
E_IN ?= $(WORKDIR)/bundle.txt
E_OUT ?= $(WORKDIR)/recovery_out
encrypt:
	$(COMPOSE) exec $(SERVICE) bash -lc 'set -euo pipefail; P_VAL="$(P)"; if [ -n "$$P_VAL" ]; then export P_INPUT="$$P_VAL"; fi; OUT_DIR="$(E_OUT)" bash $(SCRIPTS)/encrypt_bundle.sh "$(E_IN)"'

# Decrypt bundle.age using any 3 shares + passphrase
# Usage (P omitted = prompt in TTY; recommended):
#   make decrypt D_AGE=/workspace/recovery_restore/bundle.age \
#                D_SHARES="/workspace/recovery_restore/share_*.txt" \
#                D_OUT=/workspace/recovery_restore/bundle.recovered.txt
# Note: Passing P via args/env is discouraged; prefer interactive prompt or stdin in CI.
D_AGE ?= $(WORKDIR)/bundle.age
D_OUT ?= $(WORKDIR)/bundle.recovered.txt
D_SHARES ?= $(WORKDIR)/share_*.txt
decrypt:
	$(COMPOSE) exec $(SERVICE) bash -lc 'set -euo pipefail; P_VAL="$(P)"; if [ -n "$$P_VAL" ]; then export P_INPUT="$$P_VAL"; fi; bash $(SCRIPTS)/decrypt_bundle.sh "$(D_AGE)" "$(D_OUT)" "$(D_SHARES)"'

# Verify required tools inside container
verify:
	$(COMPOSE) exec $(SERVICE) bash -lc 'set -euo pipefail; bash $(SCRIPTS)/verify_tools.sh'
# Verify a bundle can be decrypted with provided shares (reads P from stdin or prompts)
# Usage:
#   make verify-bundle V_AGE=/workspace/recovery/bundle.age V_SHARES="/workspace/recovery/share_*.txt"
verify-bundle:
	$(COMPOSE) exec $(SERVICE) bash -lc 'set -euo pipefail; bash $(SCRIPTS)/verify_bundle.sh "$(V_AGE)" "$(V_SHARES)"'

# Clean sensitive artifacts in workspace
clean:
	$(COMPOSE) exec $(SERVICE) bash -lc 'cd $(WORKDIR) && rm -rf bundle* shares.all.txt share_* test_out test_min test_utf8'
