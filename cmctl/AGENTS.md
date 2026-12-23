# AGENTS.md — cmctl

Entry point for `cmctl/` (the Human operator CLI). Read the root `AGENTS.md`, `.ai/repository.md`, `.ai/boundaries.md`, and `.ai/security.md`.

## Key Rules

- **Thin Platform client**: `cmctl` operates over the Ruby SDK's `Platform` client (`/api/v1` and `/api/v1/admin`), managing Human sessions, provider/model configuration, Codex subscription authorization, model visibility, retention, and Account cost units through the same contracts as Nexus settings.
- **Credentials & sessions**: owns its private 0600 local session file without duplicating SDK transport or OAuth code. Its re-runnable setup wizard uses a process-local temporary Human session revoked on exit without overwriting a saved `cmctl` login.
- **Narrow SDK exception**: `cmctl` is the intended operator consumer for `POST /api/v1/admin/users/{user_public_id}/removal` (deliberately omitted from typed SDK resources). Model execution stays on the member plane.
- **Verification** (from `cmctl/`): `bundle exec rake && bundle exec rake build` (Minitest + RuboCop).
