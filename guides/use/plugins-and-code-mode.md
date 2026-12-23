# Plugins and code mode

rho's capabilities are plugins: tool extensions, the browser page, Telegram, lifecycle hooks and code mode. All of them are configured in one place.

## Manage plugins

**Plugins** lists installed plugins, including disabled ones, with their saved choices, effective defaults and current readiness. Edit a form or its JSON view, then **Save**. Invalid interactive edits stay in the draft and leave the saved file unchanged. **Restore default** removes an override; an explicit value equal to today's default remains a saved choice. Secret fields offer keep, replace and clear without returning the value.

The CLI uses the same owner:

```sh
rho extensions list
rho extensions enable rho.mcp
rho extensions disable rho.mcp
rho extensions configure rho.coding '[{"op":"set","path":["bash_timeout_seconds"],"value":90}]'
rho extensions configure rho.coding '[{"op":"unset","path":["bash_timeout_seconds"]}]'
```

Configuration lives in `<RHO_HOME>/settings.json`. Ordinary changes apply immediately and affect future work; a plugin with exclusive process state keeps its old instance until rho restarts and reports that in the save result. Even with every optional plugin disabled, authenticated management stays available. `rho extensions enable rho.webui` restores the browser page; the page itself never offers to switch off the plugin that serves it.

Edit the JSON file directly only while rho is stopped.

## Bundled plugins

| Plugin | Provides | Default |
| --- | --- | --- |
| `rho.coding` | File and shell tools (`read`, `write`, `edit`, `bash`, `grep`, `find`, `ls`, `file_import`, `file_publish`) and skill loading on the runner | On |
| `rho.processes` | Background process tools (`start_process`, `list_processes`, `read_process`, `stop_process`) | On |
| `rho.checkpoints` | Pre-write workspace snapshots and **Edited files** diff capture | On |
| `rho.webui` | The browser page | On |
| `rho.codemode` | The `code` tool: embedded V8 JavaScript orchestration of tools and model calls | On |
| `rho.web_tools` | `web_fetch`: read a public URL as markdown, text or a saved file | On |
| `rho.conventions` | Loads project `AGENTS.md` and `CLAUDE.md` conventions | On |
| `rho.guard` | Destructive-command and protected-root safeguards | On |
| `rho.packages` | Managed local extension packages (`list_extensions`, `manage_extension`) | On |
| `rho.until` | Acceptance-command loop (`rho run --until`) | On |
| `rho.memory_review` | Optional post-reply background memory review | On |
| `rho.compaction` | Optional model selection for Nexus context compaction | On |
| `rho.schedules` | Enables the Nexus schedule tools | On |
| `rho.images` | Enables the Nexus image tool (set `model` to an image-generation model) | On |
| `rho.lifecycle_hooks` | Executor tools at turn start, compaction and stop | On (`{}`) |
| `rho.terminal` | Interactive PTY terminals over WebRTC | Off |
| `rho.mcp` | Tools from configured MCP servers (stdio and streamable HTTP), with CLI OAuth login | Off |
| `rho.browser` | Playwright browser tools (`rho extensions enable rho.browser` when Playwright and Chromium are installed) | Off |
| `rho.ingress_telegram` | [Telegram](telegram.md) connections and target-bound Bots | Off |
| `rho.acp-client` | `delegate_agent`: delegate to another configured ACP agent (including PDF forwarding) | Off |

Web fetching reaches only public addresses unless the operator sets `allow_private_network: true`. MCP tools keep source-qualified callable names; `rho mcp`, `rho mcp enable`, `disable`, `probe`, `login` and `logout` manage servers.

Those commands manage the `rho.mcp` plugin's local connections. Their tools are
on by default for Main Agent and Bots; **Settings › Agent Presets › MCP connections
and tools** can turn off whole connections or individual tools. Subagents inherit
their parent's selection and can narrow it further in the role Preset. Nexus-managed
HTTP MCP connections appear in the same
[Agent Preset picker](agent-presets.md#connect-nexus-mcp-tools) and run in Nexus.
rho resolves stable callable names for each source when it captures an execution.
Both sources can be used together.

## Code mode

Code mode lets the model coordinate tools and model calls with JavaScript instead of one tool call per model round. The `code` tool runs a bounded program in a fresh VM with no filesystem, network, module loader, clock or randomness; the program calls declared tools and `nexus.model`, awaits real results and selects what returns to the model.

The VM runs in rho. rho must remain online while the program waits for child
results and continues executing JavaScript. Nexus retains the child tasks and
their results, but does not resume that VM after rho exits.

It is on by default. Change the global default in **Plugins → Code mode** or:

```sh
rho extensions configure rho.codemode '[{"op":"set","path":["default"],"value":"off"}]'
rho run "Compare these files" --code-mode
rho run "Summarize this project" --no-code-mode
```

The Main conversation composer has separate **Code mode** and **Subagent** buttons. Each saves the
current conversation's on/off choice immediately. Global defaults supply the initial
state of new Main conversations only; changing a default never changes existing
conversations. Side and fork copy the source conversation's choices. ACP exposes
`code_mode`. Bots always keep Code mode off; Telegram `/codemode` explains this policy.
Each Bot has its own **Subagent** switch in its settings, on by default. Turning it
off makes that Bot complete work directly in its main conversation and wait for
the result. This applies to future inputs, including its existing conversation,
and does not change already accepted workers or their captured tools.

Code mode off removes the code tool and its usage hint from new rho-authored turns;
ordinary tools remain. Subagent off removes role spawning and bounded task delegation
from new inputs. It does not cancel workers already accepted: they can still finish,
report results, and be managed through their existing conversation. Explicit native
coding harness tools retain their own configuration. The Subagent default lives under **Settings › Defaults › Agent behavior › Subagent for new Main Agent conversations** and starts on. Human-authored schedules capture the conversation's choices;
later mode edits do not rewrite them. Regeneration replays the original request with
its original tools.

## Managed local packages

While rho's protected installation roots cannot be edited directly by ordinary file or shell tools, `rho.packages` lets you develop and install personal extensions from a writable working directory. Manage them in **Plugins › Managed packages**, through `rho extensions packages`, or with the `list_extensions` and `manage_extension` (`install`, `check`, `activate`, `disable`, `rollback`) tools. Each candidate is copied into managed storage and checked before activation; extensions with exclusive process-wide state report when a daemon restart is required.

## Until mode

`rho run --until` (also `rho do --until` when rho-dev is enabled) uses rho's
observer to evaluate the stopping condition,
resolve its continuation hold and submit another attempt when needed. Work
already accepted by Nexus can finish while rho is absent. The continuation hold
waits without a deadline until rho returns or you stop the work. The next Until
attempt does not start until rho resumes that original continuation.

Until recovery reads unfinished work and its saved policy from Nexus after rho
restarts, even when the local follower cache is missing or the conversation is
archived. It checks the original Run and consumes already committed check results
without rerunning those checks, even after more than 24 hours offline. The waiting
state remains running, with no human attention needed solely because rho is offline.
Paused work stays paused; stopped, canceled or abandoned work is not revived.
Recovery requires rho's currently authorized member connection. The check and
business tools keep their execution deadlines, claims and uncertain-result handling.
New business execution still passes the ordinary permission and approval checks;
an indefinite hold does not extend an authorization window. Recovery does not
restore a lost Code Mode VM or replay an uncertain tool execution.

Retry an uncertain creation with the same request identity and the same initial
choices. Changing the prompt, Until command or attempt limit, model, modes, or
execution context under that identity returns an idempotency conflict before
changing the conversation's saved policy or environment. An unchanged retry
finishes an interrupted creation and preserves later conversation settings and
the original Until Run binding. Recovery therefore keeps the accepted attempt
limit, including after the local follower cache is removed.
