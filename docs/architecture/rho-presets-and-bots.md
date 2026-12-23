# rho Presets, identities, fallback, MCP, and WebUI auth

This internal contributor reference documents the product policies implemented across `agents/rho/**` on top of Nexus's generic kernel primitives. Package-level CLI/HTTP details live in each gem's `README.md` (`agents/rho/rho/README.md`, `agents/rho/rho-webui/README.md`, `agents/rho/rho-ingress-telegram/README.md`).

## Agent Presets, Main Agent, Bots, and Subagents

- **Agent Preset** (`rho.presets`): reusable configuration value (model, `fallback_models`, system prompt, tools, MCP exclusions, approval policy, subagent model policy). Carries no identity, Conversation, memory, credentials, or ingress bindings; import/export copies values only. Initial presets (`Personal`, `Peer`) and built-in delegation roles (`worker`, `reviewer`, `planner`, `explorer`) are editable application defaults — Nexus never branches on their names.
- **Main Agent (`Personal` / Personal Desk)**: persistent owner identity conversing across the WebUI, CLI, and direct Personal Reach channels (`agent_public_id = "personal"`, e.g. Telegram personal reach and webhook triggers); retains Agent and Speaker memory (`mode: "index"` directory by default) and the owner's `persona` (`SOUL`) slot. New Main root Conversations capture `rho.codemode`'s `default` (`on`) and core `subagent_default` (`true`) once; Side and fork copy their parent's choices.
- **Scoped Peer / Bot**: persistent named Agent identity bound to one concrete ingress destination (Telegram private chat, group, or topic), with its own welcome message, Preset reference (`Peer` by default), Home Workspace, current Conversation pointer, history, and live `subagent` toggle (Code Mode is off on Bot main Conversations). Multiple Bots (and Personal Reach) may share one physical Telegram polling connection (`rho-ingress-telegram`, sliding `input_debounce_seconds` quiet window, plus `OutboxMessage` lease-claim delivery) without sharing identity or Speaker notes. `/new` and `/resume` archive the replaced Conversation (unless its Workspace is already archived) without implicitly stopping in-flight work.
- **External vs. private Bots**: an externally facing Bot narrows declarations to `conversation/` + `speaker/` writable and `workspace/` read-only memory (`agent/` and `user/` excluded), `conversation_reach: subtree`, kernel + selected MCP tools only (Local Runner/custom tools and owner persona excluded). Changing an external Bot to private requires creating a fresh identity.
- **Subagent role & instance**: publishing a role references a Preset in the delegation directory; spawning creates a temporary execution in a child Conversation with `conversation`-only memory limit (no cross-task memory or parent notes unless passed in the brief).

## Model selection and `fallback_models` authoring

- Instance settings own the default model and base ordered `fallback_models` list (initially `[]`). A Preset with `null` inherits the base list; an explicit array replaces it (`[]` disables fallback; the primary model is never implicitly appended).
- Subagent model policy on a Preset chooses either **Follow the delegator** (captures the specific calling round's effective model, including prior fallback switches) or **Use the role Preset** (uses the role Preset's default model, falling back to `rho`'s default). Explicit per-task model overrides (including resolved natural-language requests) take precedence and capture structured selection intent + constraints for Nexus's bounded fallback engine.

## MCP selection and inheritance

- Main Agent and Bots start with all available Nexus-managed and `rho.mcp`-hosted tools, storing only `mcp.disabled_connections` and `mcp.disabled_tools` on Presets, resolved at execution acceptance into concrete Nexus `mcp_tools` imports and executor routes.
- Subagents inherit their direct parent's captured MCP set via `inherited_tool_names` and may narrow it further with their role Preset's exclusions, never restoring tools absent from the parent.

## Pairing, `webui_access` gate, and browser bearer

- Pairing happens once via Nexus OAuth (Authorization Code + PKCE S256 or Device Flow) or validated static member + executor API keys, binding `rho.<instance_id>` and its shared agent/runner address. Logging out a browser revokes only that Human lineage without rotating the daemon's runtime Agent/Runner epoch.
- `webui_access` (`open | password | nexus`; unset defaults to `open` on loopback and `nexus` elsewhere) gates browser entry to `rho`'s Agent plane:
  - Browser bearer and pending PKCE/state live strictly in tab `sessionStorage` (`GET /` serves zero credentials; no CORS/OPTIONS).
  - Nexus Human personal/admin settings (`POST /nexus/request`) require a live Nexus Human login session; an unlock-only session receives `403 human_login_required` while keeping its Agent-plane bearer.
