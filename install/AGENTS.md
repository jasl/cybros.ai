# AGENTS.md — install

Entry point for `install/` (`install/stack/`, `install/docker/`, `install/dokploy/`, `install/install.sh`, and `install/test/`). Read the root `AGENTS.md`, `.ai/repository.md`, `.ai/boundaries.md`, and `.ai/security.md`.

## Key Rules

- **Deployment vs. kernel boundary**: installation scripts and the external updater own joint container/host lifecycle and `rho` upgrades; Nexus itself manages only Nexus and its worker processes through the bounded updater Unix socket (`docs/preview-release.md`).
- **First-boot security**: ship no default setup secret and never add auto-approval helpers for agent/runner pairing. When an operator configures `NEXUS_SETUP_SECRET`, keep it private to Nexus setup and never expose it to public `rho` pages or logs.
- **Shell safety**: quote variables defensively, avoid unverified remote execution paths, and keep POSIX/bash scripts compatible with both macOS and Linux (`shellcheck` + `jq`).
- **Verification**: `RHO_INSTALL_TEST_OFFLINE=1 ./install/test/run.sh` (offline shell suite) and `cd agents/rho/rho && bundle exec rake install:check`.
