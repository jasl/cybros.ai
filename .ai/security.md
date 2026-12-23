# Security Principles

**Applies to:** every project (clauses naming Rails mechanisms apply to `nexus/`). Every security control or finding must first satisfy `.ai/boundaries.md`'s Threat-Model And Portability Gate.

## Trust Model & Local File Carve-Out

- **Three declared boundaries**: (1) Account edge (sessions, `sk-cybros-*` tokens, OAuth ceremonies); (2) `Executor` inbox/claim binding; (3) untrusted content (LLM output, tool results, ingress payloads, user uploads — controlled via tool effect profiles and approvals, not by treating connectors or the host operator as attackers).
- **Local runner access**: `rho` reading/writing user files under the user's UID is an intended capability, not an in-process sandbox target. What *remains* enforced: private `<RHO_HOME>` state/vault/log permissions (`0700` dirs, `0600` files; widened modes refused rather than silently repaired), salted scrypt `webui_password.json` with generation fencing, local control bearer + Host/DNS-rebinding checks, path-segment traversal rejection on `Rho::Home` UUIDs, and tool approval rules.

## Authentication, Authorization, And OAuth Domains

- **Default-deny**: authenticate at namespace `BaseController`s; every `skip_before_action` / `allow_unauthenticated_access` **must** pass an explicit `only:` action list (`nexus/test/code_style/skip_before_action_allowlist_test.rb`). Never rely on UI hiding alone.
- **Credential precedence**: use Rails `Token`/`Bearer` helpers, distinct prefixes, and salted digest lookups. Where both `Authorization` header and cookie exist, a present header is authoritative (failed header auth returns an error and never falls back to a cookie). OAuth consent pages (`/oauth/authorize`, `/oauth/device`) are strictly cookie-only.
- **Three separate OAuth domains**:
  1. *First-party `/oauth`*: issues Human `application`/terminal sessions and disjoint Agent/Runner lineages (`guides/reference/oauth/`).
  2. *Model-provider subscription OAuth (Codex)*: Account-admin workflow (`docs/architecture/nexus-model-plane-and-billing.md`); pinned endpoints, zero redirects/retries, fail-closed single-use grants, encrypted secrets cleared on terminal transition, never mints a Nexus principal.
  3. *Native MCP OAuth*: Human-owned external account flow (`McpConnection`); pinned MCP client PKCE/state/resource validation, destination SSRF filter, cookie-only owner callback with referrer suppressed, never replays `tools/call` on auth failure.
- **Rate limiting & bearer semantics**: rate-limit login, setup, password reset, token issuance (keyed by authenticated actor when signed in), and expensive model/run triggers. Bearers prove authority, not physical hardware — IP and `User-Agent` are audit fields only. Generate raw secrets in POROs (shown once, stored as salted digests; OAuth tokens encrypted with length bounds).

## Local State, Secrets, Parsing, And Outbound IO

- **`StateFile` single-writer discipline (`rho`)**: boot lock serializes one `RHO_HOME`; persist before use; on `StateFile::PublishedError` (rename succeeded, directory `fsync` failed) or ambiguous rotation, never retry a spent refresh token (`docs/review-precedents.md`).
- **Secrets, BCrypt, & parsing**: never commit or log real credentials/tokens (synthetic tokens in isolated local test output are non-findings). Reject NUL/unrepresentable BCrypt inputs before KDF, and run KDF outside DB transactions/locks (`database.md`). Parse untrusted JSON safely without echoing raw payloads/stack traces; bound inputs before `\A...\z` regexes. Do not treat opaque user `metadata`/`store` JSON as a secret field.
- **Outbound HTTP**: Ruby uses `httpx` (`SimpleInference::HTTPAdapters::HTTPX`) with finite timeouts and redirects/auto-retries disabled. *Standing exceptions*: Async-reactor processes (`bin/model_runner`) use `async-http`; `rho-ingress-telegram` uses `telegram-bot-ruby` over an instance-owned Faraday HTTPX adapter (`max_retries: 0`). TypeScript uses native `fetch`; Rust uses `reqwest` (`sdks/AGENTS.md`).
- **SSRF, shell, HTML, & LLM output**: parse URLs with `URI`, block loopback/RFC 1918/link-local/metadata IP ranges and pin resolved IPs on user/model-supplied URLs (`rho-web-tools` `allow_private_network: true` lifts loopback/RFC 1918 only; trusted admins configuring private model providers are exempt). Prefer Ruby APIs or argv arrays with `--` over shell strings; validate relative paths before joining; never pass untrusted/LLM content to `html_safe`/`raw`.
