# rho Application & Extension Rules

**Applies to:** `agents/rho/**`. Detailed Preset/Bot/Subagent/fallback/MCP/WebUI-auth policies live in `docs/architecture/rho-presets-and-bots.md`; per-gem CLI/HTTP details live in each gem's `README.md`.

## Application Shape & Incubation

`rho` is Cybros's first-party Personal Superagent and Cowork/coding agent (combining minimum-attention proactive coordination, Personal Desk + Whose-Turn Inbox, Always-On `mode: "index"` memory, unified Routines, governed Skill drafts, and semantic Channels/Outbox with Codex / Claude Code / OpenCode engineering parity). It runs as **one complete application** (`rho.<instance_id>`) announcing both `agent` and `runner` roles on a single Nexus address, transport credential, inbox, and admission pool (`api_only: true` disables WebUI static serving; there is no standalone runner daemon or runtime mode selector).

- **Evolve by incubation**: a running `rho` keeps `<RHO_HOME>/work` writable while `Rho::RunDeclaration.self_modification_rules` protects its own installation and `<RHO_HOME>` state/config members through kernel approval rules. Develop/verify upgrades or candidate extensions as separate instances or via the managed package command, never by letting ordinary file/shell tools mutate protected installation files.
- **Prerequisites**: bare-metal `rho` requires no Node or Python at boot; optional plugins (`rho-browser` Playwright/Chromium) validate prerequisites at startup and surface repair guidance without breaking core CLI/WebUI management.

## Settings, State Files, And Localization

- `<RHO_HOME>/settings.json` owns core settings and versioned plugin overrides via one serialized writer (`Api#configuration`, current format only — no legacy key shims). Launch flags win for that start; saved values (including saved `null`) beat `ENV` seeds; only bootstrap parameters (`home`, Nexus URL, `bind`, `port`, serving switches) remain launch-only. Write-only runtime tokens (such as Telegram) live in settings/private stores (`<RHO_HOME>/plugins/<id>/`), never extra `ENV` vars.
- `StateFile` under `<RHO_HOME>` (0700 dirs, 0600 files, single-writer boot lock; widened permissions refused rather than silently repaired) owns atomic credential/state persistence. On `StateFile::PublishedError` (rename succeeded, directory `fsync` failed), treat the write as published and never retry (`.ai/security.md`).
- **UI localization (current implementation)**: human-facing strings live in Ruby hashes (`agents/rho/*/lib/**/locales/en.rb`) and ES module catalogs (`agents/rho/rho-webui/webui/locales/en.js` + plugin `webui/**/locales/en.js`) resolved via `webui/kernel/i18n.js` (`{var}` text-only interpolation; missing keys or missing interpolation variables throw `Error` so untranslated UI keys fail tests immediately). Model-facing prompts, tool descriptions, and wire identifiers are never translated. Multi-locale runtime switching remains deferred (`docs/plans/DEFERRALS.md`).

The text-mode `rho run` TTY emits OSC 7501 for its one-shot command lifecycle. `rho-env` owns per-terminal program reports and their presentation. The Whose-Turn Inbox derives human waits from the workspace Run attention projection. Channel routes use the daemon context’s `personal_desk` and `channel_bot_conversation` methods to resolve the destination in the event’s workspace.

## Package Map

- `rho`: core daemon, `exe/rho` CLI, SDK wrapper, extension loader (`Api#register_route`, `register_command`, `background`, `register_webui`, `register_webui_module`), `nexus` / `claude` / `codex` tool-style adaptations, Side branches, and composer timing (`steer` default, `queue`, `steer_now`).
- `rho-env`: library (`Rho::Env::Executor`) owning filesystem/process primitives, checkout skills, checkpoints/restore, worker-pool resource permits (held until handler + hooks exit), and the `webui/terminal/` xterm + WebRTC terminal module.
- `rho-webui`: Personal Superagent browser interface combining a React 19 + TypeScript + Tailwind CSS 4 workbench bundle (`src/` compiled via Bun into committed static `webui/bundle/` so end-user installations require zero Node/Bun runtime) with slot-based dynamic plugin module hosting (`modules/<id>/<key>/`, `SlotHost` DOM bridge), a 4-tier navigation layout (`Personal Desk` · `Inbox` · `Routines` · `Knowledge` at top; `Channels & Peers` and `Settings` including `Plugins` & `Nexus` at bottom; `Cmd+K` command palette), resource-path routing (`/workspaces/<id>/conversations/<id>`, `/plugins/<id>`, `/panels/<key>`), `sessionStorage` bearer, and `POST /nexus/request` Human-credential proxy for Nexus settings.
- `rho-codemode`: `code` tool + stateful JS VM over Nexus's claim-scoped `operations` / `observation` bridge (`code_mode` and `subagent` captured per root Conversation).
- `rho-ingress-telegram`: Telegram polling, allowlists, `input_debounce_seconds` quiet window (0–10s, default 2s), and multi-Bot routing over one physical Telegram token/worker.
- `rho-mcp`: MCP gem client (`stdio` on runner address; streamable HTTP on agent address; CLI loopback OAuth).
- `rho-web-tools`: `web_fetch` (HTTPX + `UrlRule` SSRF filter, 1 MiB HTML bound; `allow_private_network: true` opt-in lifts loopback/RFC 1918 only).
- `rho-browser`: Playwright runner extension.
- `rho-acp` & `rho-acp-client`: stdio ACP peer executable and `delegate_agent` extension relaying child permissions to `rho`'s approval floor.
- `rho-dev`: source-checkout development/inspection CLI verbs (excluded from distributions).
