# E2E diagnostics

The harness has two independent dependency closures:

| Lane | Owns | Run from |
| --- | --- | --- |
| Protocol | Nexus/SDK contracts with SDK-driven fake Agent and Runner peers | `e2e/protocol` |
| Products | Real rho/rho-env, tools, filesystem, checkpoints, UI and installation | `e2e/products` |

Each lane owns its Gemfile, lockfile and Rakefile. Run `bundle install`, then
`bundle exec rake` in the lane. `bundle exec rake smoke_harness_test smoke rubocop`
is its bounded CI gate. The root `bundle exec rake` dispatches both bundles;
`rake protocol` and `rake products` select one. Shared `support/` contains no rho
runtime dependency. Protocol CI temporarily removes `agents/rho` before its gate,
so a passing run proves independence from the product source as well as its gems.

The product lane's `rake realtime` and real-model diagnostics are explicit opt-ins.
The diagnostic commands below run from `e2e/products` unless a section names
another directory. Each lane has its own journey manifest, isolated world databases
and process lifecycle. Numeric groups retain their prior category keys; gaps are
intentional and convey no execution dependency.

## Journey coverage review

The 2026-10-24 review reduced ordinary native journeys from **358 to 179 cases (50%)**.
The [case-by-case audit](journey_review.csv) records every ordinary and realtime case,
its original group and source location, measured baseline time when available, decision,
replacement coverage for each removal, and its current group and name when retained.
Original source locations describe the pre-reduction tree at `7ea3391ff`; deleted cases no
longer have a current location. An empty timing means unmeasured, not zero seconds.
`native_seconds` records a successful reduced-suite or focused-final execution, distinguished
by `native_result`. Per-case Minitest timings include that case's setup/teardown, but exclude
outer world startup and do not sum to concurrent wall time.

| Coverage category | Before | Retained |
|---|---:|---:|
| Browser and configuration | 21 | 12 |
| Connection lifecycle | 11 | 8 |
| Conversation execution | 64 | 33 |
| Delegation and scheduled work | 26 | 14 |
| Identity and access | 19 | 5 |
| Inference and media | 42 | 18 |
| Memory and history | 12 | 4 |
| SDK and external agent protocols | 38 | 19 |
| Telegram ingress and delivery | 48 | 25 |
| Tools and runner lifecycle | 77 | 41 |
| **Ordinary native total** | **358** | **179** |

The retained journeys exercise real process, browser, principal, persistence and background
lifecycle boundaries. Removed cases repeat an existing journey or test owner-level behavior
already covered by package, request, service or browser component tests: CRUD and field
matrices, formatting, policy variants, parser cases and local state transitions. Rewind and
web-fetch journeys also shed repeated local edge-case matrices while retaining the real
Runner restore/undo and approval/spill flows. Assertions in the other retained cases stay intact.

The three installation cases and 13 opt-in realtime cases are unchanged. Including those,
the audited inventory is 374 → 195 cases; ordinary journeys including installation are
361 → 182. Offline harness tests, paid/manual diagnostics, the separately supplied stack
installation and API-load measurement are outside this reduction. Keep their distinct
verification purpose; a smaller journey count does not replace those checks.

The execution groups decreased from 17 to 12 to avoid paying for mostly empty Nexus worlds.
They combine compatible categories while separating shared-Human writers and suites with
per-test sign-in/device-grant ceremony. The authoritative file membership is in
[`products/support/journey_groups.rb`](products/support/journey_groups.rb) and
[`protocol/support/journey_groups.rb`](protocol/support/journey_groups.rb):

| Group | Main journeys |
|---|---|
| 1 | Prompt assembly, conversation configuration, named agents, ACP agent, web fetch |
| 2 | Approval, memory, history, Runner selection, rewind and external MCP |
| 3 | Kernel/SDK contracts, media, schedules, spawn, installation |
| 4 | Device/daemon lifecycle, CLI smoke, inference recovery, workspace lifecycle |
| 5 | Telegram bot connection and controls, ask inbox, executor relay |
| 6 | Telegram group observation and execution permissions |
| 7 | Turn execution, regeneration, background work, result DAG, code mode |
| 8 | Telegram ingress, history, memory and commands |
| 9 | Telegram workspace ownership, Nexus MCP and offline Agent execution |
| 10 | Telegram media/delivery, language SDKs, standalone Agent and ACP client |
| 11 | Active participation, memory review, household and T3 |
| 12 | Browser onboarding, settings, questions and installed packages |

For native macOS acceptance, with PostgreSQL and the documented package/browser toolchains
installed, run from this directory:

```sh
env -u E2E_LIVE -u E2E_INSTALL_HOST E2E_WORLDS=2 \
  X='/(?:InstallContainerTest|InstallComposeTest|InstallHostTest)#/' \
  bundle exec rake
```

This runs the offline harness, all 179 ordinary native journeys and RuboCop. Installation,
realtime and manual measurements retain their explicit prerequisites and separate commands.
For a scoped change, select the affected case with `N=` in `e2e_serial` or `e2e_group[k]`;
the full suite is for broad acceptance, not every implementation slice.

Native macOS verification on 2026-10-24 exercised all 179 retained cases. The full traversal
took **45m34s with two worlds**, compared with approximately 75 minutes for the earlier
remaining-journey run. That earlier run excluded the 13 smoke cases now included here, so this
is an observed comparison, not a controlled timing benchmark. The case-count reduction is 50%.
Two SDK cases initially exposed a first-page-only Agent-list assumption after consolidation;
both language drivers now follow cursors with a one-row page. A focused final run passed both
SDK directions and the ACL/history fixture cleanup: four cases, 214 assertions, no failures,
errors or skips. A second full traversal was unnecessary for those scoped repairs.

Replacement checks passed 1,125 package/request/service/DOM tests. The offline harness ran
754 tests with no failures/errors and one optional manual-dataset skip; RuboCop checked 454 files without offenses.
TypeScript typechecking, Rust formatting and the Rust E2E driver's Clippy check passed.
Installation, realtime and paid diagnostics were not part of this verification run.

## Offline Agent execution

The core offline journeys pair an SDK Agent, submit from a child process that exits
at the accepted input receipt, and observe completion through a fresh public SDK
client. They use `ExecutorProcess` for an independent Runner and the existing MCP
fixture; no Rho application daemon advances those runs.

- `offline_agent_test.rb` covers multiple Runner/MCP rounds, durable human approval
  and questions, attachment downloads, image generation and restart recovery.
  Its application-executor journey kills a process after a journal append,
  compares that claimed write with an unclaimed sibling at expiry, and checks
  the journal after a member reviews the first and retries the second.
  Its Conversation cost-limit journey completes one counted MCP write, holds a
  priced model task and its dependent, raises the cap through the public API, and
  retries the original task without repeating the write or replacing the execution.
- `schedules_test.rb` covers model-created schedules, frozen agent configurations,
  independent scheduled children and exact result callbacks. A scheduled child
  with a required offline application hook appears in the Human attention list
  and publishes one passive receipt after the original execution is repaired.
  Another recurring check reads a real Runner file eleven times. Ten normal
  results each leave a receipt and the incident produces one parent model call.
  The independent Runner journey checks that a Human can read the scheduled
  result after the submitting program exits.
- `delegate_compaction_test.rb` covers a generic executor delegate and one kernel
  fallback after that executor dies and its announced timeout expires.
- `until_test.rb` and `codemode_test.rb` retain Rho's application boundaries. An
  independent Runner can finish an accepted check while Rho is offline; Rho still
  owns authoring the next `--until` attempt and the live code VM.

Run the offline boundary set in one isolated world:

```sh
# From e2e/protocol:
bundle exec rake e2e_serial N='/OfflineAgentTest|SchedulesTest|DelegateCompactionTest/'
# From e2e/products:
bundle exec rake e2e_serial N='/UntilTest/'
```

## Runner admission measurements

Two manual, model-free measurements exercise the shared Runner path. Run them
from `e2e/products/`:

```sh
bundle exec ruby manual/runner_admission/local.rb
bundle exec ruby -Itest manual/runner_admission/relay.rb
```

`local.rb` uses fake Nexus IO and synthetic 50 ms handlers to measure recovery,
startup overflow and mixed resource calls through the shipped Runner/Pool. `relay.rb`
boots the isolated executor-relay world and measures real rho control → Nexus →
Runner reads at serial and eight-call concurrency. Neither makes model calls.
Set `ADMISSION_OUTPUT` to an ignored/local JSON path to retain results;
`ADMISSION_SAMPLES` controls calls per relay arm (default 24).

The local measurement reports batch completion offsets; the relay reports each
request's elapsed time. Compare like-for-like runs with the same fixture and
sample count. These bounded diagnostics do not establish desktop automation,
production capacity or a release latency guarantee.

## Local evaluation artifacts

Generated records, provider captures and temporary analysis stay under the ignored
`artifacts/` directory. They may contain private environment or provider output and
are not regression fixtures. The local layout is:

| Directory | Contents |
|---|---|
| `artifacts/evals/<label>/invocation-*/` | Traces, requests, logs and run diagnostics retained separately for each invocation |
| `artifacts/evals/runs/` | Run records, generated scorecards and ledger |
| `artifacts/evals/analysis/` | Retired one-off analyzers, counts and report fragments |
| `artifacts/bench/captures/` | Historical captures from the retired compose matrix probe |
| `artifacts/compose-probe/` | Historical captures from the retired single compose probe |
| `artifacts/fixtures/` | Previously captured evaluation fixtures, kept locally |
| `artifacts/screen-history/` | Retired experiment definitions and their batch-specific tests |
| `artifacts/screen-readouts/` | Historical readouts from the retired screen experiment |

Reviewed historical conclusions remain in [`evals/analysis/`](products/evals/analysis/README.md).
Ordinary tests use small authored inputs, including the synthetic model policy in
`support/fixtures/evals/bench.yml`. Real model targets belong to the explicit manual
evaluation configuration in `evals/bench.yml` or the documented environment options.
Tests of model-specific adaptation or provider protocols may name the models whose
behavior they exercise.

## GitHub smoke and local acceptance

GitHub Actions runs key harness tests, RuboCop and a single smoke world:

```sh
E2E_WORLDS=1 E2E_DEADLINE_SECONDS=300 E2E_TEARDOWN_DEADLINE_SECONDS=60 \
  bundle exec rake smoke_harness_test smoke rubocop
```

The smoke task reuses all tests in `device_connection_test.rb`, `rho_run_test.rb`
and `rho_core_only_test.rb`: browser pairing, SDK credential rotation/revocation,
runner re-pairing, CLI conversations and streaming, questions/approval/timeout,
and an actual runner file write. It uses one isolated Nexus with the local fake
provider and requires the Nexus, rho and E2E bundles, PostgreSQL, Bun and Chrome.
It needs no Docker image or separate cmctl bundle. CI saves the complete smoke
log and any failure diagnostics, and bounds the job at ten minutes.

GitLab runs the same smoke checks on Docker runners. Each job has 30 minutes
including dependency installation. The smoke task gets 540 seconds for startup
and journeys plus 60 seconds for cleanup. For protocol smoke, `agent_sdk_rust`
publishes the locked Rust driver as a pipeline artifact. The browser job builds
the TypeScript SDK and sets `E2E_SDK_DRIVERS_PREPARED=1` so the harness uses
both builds without needing Cargo in the browser image.

The smoke harness checks product contract fixtures, tool declarations and rule
grammar, fake-provider wire behavior, process deadlines/cleanup, isolated boot
configuration, failure capture and the test-world manifest. Benchmark, evaluation
and reporting harness tests remain in the complete local `harness_test` task.

The full `bundle exec rake` remains available for broad local acceptance. Cross-project
changes normally need the affected integration cases, selected under the repository's
[verification scope rules](../.ai/ci.md). Container and Compose acceptance additionally
requires the installation image built locally.

Group 10 exercises the TypeScript and Rust SDKs in separate processes. It needs
Node 22.13+ or Node 24, pnpm as declared in the TypeScript SDK's `package.json`,
and a Rust toolchain with Cargo meeting the minimum in the Rust SDK's `Cargo.toml`.
Nexus asset preparation still uses Bun. Install the TypeScript
dependencies once from its project directory before running this group or the
full gate:

```sh
# From the repository root:
cd sdks/typescript
pnpm install --frozen-lockfile
cd ../../e2e
# From e2e/protocol:
bundle exec rake 'e2e_group[10]' N='/SDKLanguagesTest#/'
```

The harness builds both SDK drivers once per group process, using the installed
TypeScript dependencies through pnpm and `cargo build --locked`. It starts the
TypeScript driver with tsx on Node and does not install packages implicitly.
The full gate also runs this SDK group:

```sh
# From the repository root:
docker build -f install/docker/Dockerfile --target browser -t rho-install-test:browser .
cd e2e/products
bundle exec rake
```

Full coverage includes the other conversation, recovery, Telegram, memory,
scheduling, tool and installation journeys. A green smoke run does not cover
those cases. The host installation lane remains an explicit local opt-in;
an installation skip never establishes that installation works.

Product journey logs include the actual Ruby command, the Minitest seed, and each
test's elapsed time. Preserve a failed group's `tmp/e2e_groups/<group>.log` before
another full run overwrites it. The command matters for reproduction: Minitest's
Rake task randomly orders file loading before the reported seed takes effect.
Repeating a seed alone does not restore that load order, and invoking `:cmd`
afterward generates a new order. The original command and seed together identify
the class and method order that ran.

Each world drops its own primary, queue and cable databases after a successful
run, a failed journey or a failed startup. Cleanup also runs on `Ctrl-C` and
`TERM`: the parent allows both the journey's nested worlds and its outer world
to finish cleanup before forcing a stuck process to exit. A failed drop fails
the run and receives one bounded retry at process exit. These paths use the
world's exact generated database names and never sweep other runs or development
databases. Failed runs keep redacted diagnostics under `artifacts/failures/`;
database dumps require `E2E_DATABASE_DUMPS=1` and do not keep the live databases.
`SIGKILL` or a host crash cannot run exit cleanup; any resulting leftovers need
explicit cleanup after confirming that their run has ended.

## Agent API parallel load

`E2E_AGENT_API_LOAD=1 bundle exec rake agent_api_load` runs 16 and 32 parallel
clients against an isolated Nexus using the public member and executor APIs. It
creates short tool tasks, claims and commits them, and exercises events and Store
CAS without model calls. This measurement is excluded from the default gates.
Each width completes 128 tool tasks and 24 event reads per worker. Results in
`artifacts/agent_api_load/last.json` include request counts, HTTP statuses,
per-route latency percentiles, Rails query counts and worker failures. The test
requires no worker failure or HTTP 429 response. Its timings include the isolated
development server, logging, scheduling and loopback HTTP; they do not establish
production capacity or model inference performance.

## Docker stack installation

[The disposable stack driver](products/manual/stack_installation.sh) builds and runs the
upgrade journey from one published UTC release tag. From `e2e/products/`, after
`bundle install`, run:

```sh
bash manual/stack_installation.sh 2610111234
```

Choose a tag already published for Nexus, rho and the updater. The driver uses
the selected local Docker context and its native Docker builder. Remote Engines,
`DOCKER_HOST`, and a separate remote builder are unsupported: the journey mounts
local fixture source and installation paths. Chrome and its matching driver must
be installed locally; `E2E_CHROME_BINARY` and `E2E_CHROMEDRIVER` remain available.

The driver creates a fresh temporary directory, unique Compose project and free
loopback ports, and prepares the current joint installer with `--yes --no-start`.
It derives local Nexus and rho images from the selected release, changing only
their OCI version label to one minute earlier, and selects those initial images
in its own `images.env`. Published image repositories remain the upgrade sources,
and the updater starts on the target release. No image is pushed. This fixture
proves image replacement, data preservation and runtime continuity; it does not
qualify a schema migration between distinct application versions.

On success, failure or interruption, the driver captures service logs and removes
only its application and updater Compose projects. It retains the printed
temporary directory, data, logs and uniquely tagged local fixture images for
diagnosis. Browser artifacts remain under `artifacts/stack_installation/`. It does
not accept an existing installation directory. To run the journey against a
separately prepared disposable stack, use the manual setup below.

[StackInstallationTest](products/test/stack_installation_test.rb) is an opt-in journey
against an already running, fresh disposable stack from the
[joint installer](../install/stack/README.md). Use a separate installation
directory, Compose project name and ports; the account must not have been
created yet. For example, from the repository root:

```sh
CYBROS_PROJECT_NAME=cybros-stack-check \
CYBROS_NEXUS_PORT=13300 CYBROS_RHO_PORT=17777 \
CYBROS_NEXUS_URL=http://127.0.0.1:13300 CYBROS_RHO_URL=http://127.0.0.1:17777 \
sh install/stack/install.sh --dir "$HOME/cybros-stack-check"

cd e2e/products
bundle install
E2E_STACK_DIR="$HOME/cybros-stack-check" \
E2E_BASE_URL=http://127.0.0.1:13300 \
bundle exec ruby -Itest test/stack_installation_test.rb
```

The browser harness needs Chrome and its matching driver. Optional
`E2E_CHROME_BINARY` and `E2E_CHROMEDRIVER` select local binaries. The Ruby bundle
and browser are developer test dependencies, not installation prerequisites.

The journey starts from rho's ordinary public URL and chooses **Connect to
Nexus**. The first-boot page retains the authorization request and creates the
first owner without requiring a Setup secret. Creating the owner establishes
the Nexus browser session, resumes authorization and returns to rho without a
separate password or pairing screen. The optional `NEXUS_SETUP_SECRET` guard is
covered separately by [ApplicationLoginTest](products/test/application_login_test.rb),
which explicitly configures a secret and checks rejected and accepted values.

The test signs out and exercises both Code and Device login while checking that
the existing Agent and Runner identities and credential epochs remain unchanged.
The original browser tab also retains a valid Human session across a rho restart.
The container's `cmctl` configures a fictional provider and model. An E2E-owned
fake provider container on the stack's private Docker network supplies a WebUI
conversation; no external model provider is called. The test checks model
discovery, clears the synthetic key, preserves identities and credential epochs
on repeated startup, and verifies that starting services cannot reverse explicit
revocation. Browser JavaScript errors fail the journey. Its console record keeps
expected HTTP disconnects during service replacement; an initial conversation-list
409 is accepted only during first login and only after the same list succeeds once
the default workspace is adopted. Desktop and narrow screenshots are captured. The journey is excluded
from default groups and skips unless both `E2E_STACK_DIR` and `E2E_BASE_URL` are
supplied.

To include real browser-driven Nexus and rho upgrades, set
`E2E_STACK_UPGRADE_RELEASE` to the UTC `yyMMddHHmm` tag served by the configured
image repositories. The journey selects that exact tag in Rho. Start the disposable installation's Nexus
and rho on earlier releases with the independent updater enabled. The Nexus
releases must carry their matching version labels and be reachable by both Docker
and the updater. The journey checks the candidate, confirms it through Rho's
**Settings → System upgrade → Nexus** page, waits for the durable receipt, and verifies that Nexus,
jobs and model_runner were replaced with the selected Nexus image and the page
reconnected. rho's container ID, image and start time must remain unchanged.
The installation owner's status must report the actual separate component
versions and no single release for that mixed installation; Rho's Nexus card reports
the installed Nexus version. After verifying the recovered active loop and retained data,
the journey upgrades **Settings → System upgrade → rho** to the same release.
Only rho's container, image and start time change in this second phase; Nexus,
jobs and model_runner retain their complete snapshots. The same browser tab
reconnects to the rho receipt without logging in again. Both component versions
then match the installation's reported release. Both fixture images must contain the current upgrade interface and maintenance mechanism. The joint installer's `./cybros update [TAG]` remains the separate
operator command for upgrading both applications.

Before accepting the upgrade, the journey starts a real model request against
the fake provider and a model-authored Bash tool on the surviving Runner. Both
wait on E2E-owned file gates. The journey releases them only after observing the
saved `draining` phase while Nexus remains online. After the real HTTP outage,
it checks that the original model request was issued once, the tool's effect and
published result occurred once, and the original Agent loop completed. No test
helper changes a kernel task or writes a result.

After each component upgrade, the journey verifies conversation history, uploaded bytes
after deleting their original source file, settings, configured model/provider,
credentials and private deployment files survived, then sends another fake-model
conversation after both upgrades. It also checks each visible preflight report
and the retained Nexus pre-migration database backup receipt. The rho-only phase
creates no database backup and starts no additional active-work fixtures.
No external model provider is called.
The backup checkbox must start checked. Set `E2E_STACK_UPGRADE_BACKUP=false`
to uncheck it before the release check and verify the saved choice, skipped
backup message, and absence of a SQL export. The same data-preservation and
component-specific container checks still apply.

```sh
E2E_STACK_DIR="$HOME/cybros-stack-check" \
E2E_BASE_URL=http://127.0.0.1:13300 \
E2E_STACK_UPGRADE_RELEASE=2610080800 \
bundle exec ruby -Itest test/stack_installation_test.rb
```

To rehearse a full installation restore as part of that journey, also set
`E2E_STACK_RESTORE_DIR` to an absolute, empty disposable directory. After the
upgrade, the test stops the stack, runs `backup` and `restore`, and verifies a
copied work file and relative symlink. It removes the old stopped application
and updater containers, then starts the same Compose project from the restored
directory. Public API and browser checks verify retained accounts, pairing,
settings, provider configuration, history and uploaded attachment bytes. The
test parks the existing rho tab during this offline restore and resumes its
conversation reads after stored credentials are adopted; the same tab stays
active throughout the preceding Nexus-only upgrade. The strict console check
still rejects unexpected errors. The source installation data is retained,
and the restored stack remains running
for inspection. Stop it using the restored directory's `./cybros stop`.

For local fixtures, the same built Nexus application can be labeled with two
distinct release tags and served by a loopback-only test registry, alongside the
earlier rho image. This proves Nexus image replacement, rho continuity and data
preservation across the upgrade lifecycle; it does
not qualify a future schema migration. The updater's offline suite separately
tests failed/interrupted migrations, exact replay, conflicting starts and
recovery without repeating a migration. Run all its tests from
`install/stack/updater` with
`ruby -Itest -e 'Dir["test/*_test.rb"].sort.each { |file| require_relative file }'`.

The test closes its browser and removes its fake-provider container. Unless the
explicit restore drill is enabled, it does not tear down the supplied stack. Inspect diagnostics under
`e2e/products/artifacts/stack_installation/`, then stop the disposable stack with its
`./cybros stop` command. Do not point this journey at an existing personal
installation or delete its data as part of test cleanup.

## Model management

Install each participating Ruby bundle first: run `bundle install` in `nexus/`,
`agents/rho/rho/`, `cmctl/`, and `e2e/` from the repository root. The journey launches
cmctl and rho with their own frozen Gemfiles and lockfiles.

`bundle exec ruby -Itest test/model_management_test.rb` boots an isolated Nexus,
local fake provider and rho daemon. It configures a catalog API-key lane through
`cmctl`, discovers available models with `rho models`, and completes a real
`rho run` conversation. The fake provider requires the synthetic key supplied
through the CLI. The journey also checks denied member-plane administration,
non-admin login, model hide/unhide, explicit-reference refusal while hidden,
disable, key removal and logout. It uses no real provider key.

The custom-model journey creates a provider connection and model through the
same CLI, discovers upstream IDs, then executes an unpriced model without
restarting Nexus or rho. It edits the model to explicit zero pricing and runs
it again, checks the report's exact token quantities and incomplete money, and
removes/recreates the custom provider using its retained Policy version.

## Telegram ingress

`bundle exec ruby -Itest test/rho_setup_test.rb` runs the onboarding wizard against
the same isolated Nexus and keyed fake provider. Terminal answers are deterministic;
a loopback HTTP service replaces Telegram while its real Client and polling worker
run unchanged. It uses the real Human settings API, existing browser account/device
ceremony, saved default model and live settings updates without restarting rho;
a normal `rho run` omits `--model` to prove that the default is used. It also
checks private bot-token storage, secret-free output, rerun preservation and
revocation of each temporary Human setup session. A synthetic `/start` proves the
worker reveals the sender ID and preserves its consumed update across configuration.
No external bot or paid provider is called.
Failure logs are retained under `artifacts/rho_setup/`. The journey removes its
synthetic provider key and disables its lane before and after use.

`bundle exec ruby -Itest test/rho_settings_test.rb` drives the GUI journey: connect
Nexus, enable Telegram, save a shared Connection, create a Bot with its Home Workspace,
bind its fixed target and owner, edit access lists, configure a model on Nexus, and
return to rho. It changes working-directory and
shell-timeout defaults live, executes a command in the changed directory, and
receives a Telegram reply using the selected model. Desktop and narrow screenshots
and browser-console output are retained under `artifacts/rho_settings/`. The same
local Telegram HTTP service and fake model provider keep all external IO synthetic.
The journey also checks that Web tools are active without an enablement override
and that plugin descriptions are visible. A separate browser case configures a
missing Playwright driver, verifies that activation fails with repair guidance and
no browser tools, and continues using core settings. Its expected HTTP 503 remains
in the browser log; other browser errors still fail the test. The WebUI site-approval
journey exercises the default Web tools plugin through actual `web_fetch` calls.

From this directory, run a Telegram suite with
`bundle exec ruby -Itest test/rho_telegram_test.rb`, substituting one of the
following entrypoints for a focused concern:

- `rho_telegram_test.rb`: admission, batching and supplementary delivery.
- `rho_telegram_controls_test.rb` and `rho_telegram_history_test.rb`: commands,
  queues, resume and history operations.
- `rho_telegram_workspace_test.rb`: workspace switches, schedules and result destinations.
- `rho_telegram_media_test.rb` and `rho_telegram_delivery_test.rb`: media and delivery
  after activity through another surface.
- `rho_telegram_group_test.rb`: shared group observation and controls.
- `rho_telegram_memory_test.rb` and `rho_telegram_permissions_test.rb`: Bot and
  Speaker memory, external authority and delegated work.
- `rho_telegram_participation_test.rb`: active-room judgments and confirmed replies.
- `rho_telegram_bots_test.rb`: shared Connection routing, separate Bot identities,
  portable Presets and browser configuration.

The default `bundle exec rake` includes every entrypoint once. The suites share
setup and helpers without inheriting runnable cases from each other; separate
worlds keep transport recovery and daemon restarts within the ordinary group deadline.
Each boots an isolated Nexus world, pairs a real rho daemon, and drives the shipped Telegram
Runtime and Bridge. The Runtime suites use a recording Bot API client; the Bot
suite uses a local HTTP service and the daemon's actual poller. The daemon loads the real
plugin and declares fixed Bot targets. A test prelude disables the Runtime suites' network poll.
All model requests use the local fake provider. No real bot or provider token is
needed, and no Telegram request is sent.

The suites cover explicit allow, external speaker attribution, accepted-input
replay after a lost acknowledgement, shared group observation without inference,
group exclusion of personal memory and skills, exact question answers, and
separate original and asynchronous supplementary outbound messages. Busy-input
coverage proves that `/steer` reaches the existing turn while ordinary input
waits, unsupported `/side` and `/btw` commands create no fork or input and leave
the selected conversation unchanged, and `/stop` cuts the current conversation
while preserving earlier work. It does not
claim acceptance against Telegram's live API. Diagnostics are written under
`artifacts/rho_telegram/` on failure; the owned daemon, Nexus world and database
are stopped and removed by teardown. Browser binary overrides are the same as
the other pairing journeys above.

## Manual Codex authorization

The manual OAuth commands live here and run with Nexus's bundle against its
existing development database. They call the same authorization and credential
commands as the product, and are never loaded by Nexus or the default E2E tasks.
Run from `nexus/`:

```sh
RAILS_ENV=development bundle exec rake -f ../e2e/products/manual/codex_authorization.rake codex_authorization:manual:status
RAILS_ENV=development bundle exec rake -f ../e2e/products/manual/codex_authorization.rake codex_authorization:manual:start
RAILS_ENV=development bundle exec rake -f ../e2e/products/manual/codex_authorization.rake 'codex_authorization:manual:step[SESSION_PUBLIC_ID]'
RAILS_ENV=development bundle exec rake -f ../e2e/products/manual/codex_authorization.rake codex_authorization:manual:refresh
```

Enable the `codex_subscription` provider lane before `start` or `refresh`. These
commands create ordinary OAuth sessions, which development workers may advance
automatically. `step` explicitly advances one recorded session, makes at most one provider call, and prints
the user code and verification URL when human approval is needed. Every command
refuses CI and non-development environments.
Keep the same database between commands so the session remains available.

For a local seed, set `CODEX_AUTH_FILE` to a Codex auth.json file and run
`codex_authorization:manual:dev_import` with the same Rake file. It enables the
lane if necessary and installs the access/refresh pair through the ordinary
credential command, but refuses while an OAuth session is pending. Output
contains only the credential's public locator, expiry and account-identity
presence, never token values. The file is a seed: Nexus owns subsequent token
rotation and does not synchronize it back to the CLI. Do not keep the CLI
independently rotating that same seed. Production uses the device-start flow.

The offline regression tests also use the Nexus bundle; from `nexus/` run:

```sh
RAILS_ENV=test bin/rails test ../e2e/products/manual/codex_authorization/dev_import_test.rb ../e2e/products/manual/codex_authorization/commands_test.rb
```

## Manual OpenRouter smoke

`live_openrouter` runs directly through the vendored `simple_inference` client. It starts no
Nexus, rho, browser or database. Select OpenRouter's own model IDs, without the catalog's
`openrouter/` prefix; this diagnostic does not change the shipped model definitions.

With `OPENROUTER_API_KEY` supplied privately in the process environment, run from `e2e/products/`:

```sh
RAILS_ENV=development E2E_LIVE=1 \
  E2E_OPENROUTER_CHAT_MODELS=moonshotai/kimi-k3.1-pro,deepseek/deepseek-v4.1-flash-1017,z-ai/glm-5.3-flash \
  E2E_OPENROUTER_TOOL_MODELS=moonshotai/kimi-k3.1-pro \
  E2E_OPENROUTER_VISION_MODELS=tencent/hy4,deepseek/deepseek-v4.1-flash-1017 \
  bundle exec rake live_openrouter
```

Each chat model gets three streamed requests: remember a marker, call one declared lookup tool
using that marker, and consume its result. The first request includes leading system and developer
messages; the second deliberately adds a changed developer message after assistant history.
That shape is an explicit compatibility probe, not rho's ordinary unchanged-lead replay. The tool is a local
diagnostic lookup, not a rho Runner. Tool selection is `auto`: the model must choose the declared
tool from the task, rather than relying on a provider supporting forced tool selection.
Assistant messages, including native reasoning, are replayed
unchanged. Each vision model gets two requests: name a generated picture's colour, then name its
shape from history without another attachment. A tool-only model gets a two-request lookup and
result-consumption case, without the conversational memory check. Chat and tool cases enable
reasoning; vision disables it. A
missing reasoning trace is recorded as an observation, not invented as a success.

For an explicit follow-up at one serving endpoint, set `E2E_OPENROUTER_PROVIDER` to its
OpenRouter provider slug (including any endpoint suffix). This diagnostic-only override sends
`provider.only` and `allow_fallbacks: false`, preserving `require_parameters: true`; it applies
to every selected case in that invocation. Omit it for ordinary broker routing. The actual
request and reported serving provider remain in the capture.

`E2E_OPENROUTER_REASONING_MODELS` adds a two-request off/on comparison for each selected
model and requires that provider pin. It asks the same picture question twice without history,
changing only `reasoning.enabled` from `false` to `true`, with a 1024-token output ceiling.
It never sets `exclude`. The off case requires no returned reasoning and zero reported
reasoning tokens; the on case requires returned reasoning or positive reported reasoning tokens.
Missing token usage stays unknown. These two cases are independent, so both run even if one
fails. For example, run this comparison by itself:

```sh
RAILS_ENV=development E2E_LIVE=1 \
  E2E_OPENROUTER_REASONING_MODELS=deepseek/deepseek-v4.1-flash-1017 \
  E2E_OPENROUTER_PROVIDER=deepseek \
  bundle exec rake live_openrouter
```

The first, combined chat/tool/vision example plans 15 requests with a 4096-token output ceiling;
the reasoning comparison example plans two requests with a 1024-token ceiling. Every request has
a 120-second timeout.
There are no automatic retries. A failed prerequisite skips its dependent requests and does not
stop other models. The command refuses CI, missing opt-in, missing credentials and any environment
other than development; it never loads a dotenv file itself.

Standard output names the counts and a fresh, ignored `tmp/openrouter-smoke-*.jsonl` capture.
Each record keeps the actual request role sequence, serving provider when reported, stream events,
finish, usage, reasoning bytes/blocks and reported reasoning tokens, outcome and request/response
bodies; HTTP headers and credentials are excluded.
Failures remain in that capture and return a nonzero exit. These small observations demonstrate
wire behavior for the selected request shapes, not model quality, uniform provider-pool limits,
or full Nexus/rho acceptance. Normal harness tests use synthetic responses and make no paid calls.

## Deferred tool discovery

`live_deferred_tools` compares eager declarations with rho's default deferred
declarations through ordinary conversations on `deepseek/deepseek-flash`. Each
arm reads a file in a cold turn, repeats in the same conversation, then reads
through a newly paired second Runner. The eager control changes only the
declaration's `defer_loading` flags through the public profile API. The real
read result and its accepted/claimed Runner are checked through public APIs;
the final reply must exactly match the file's sentence.

```sh
RAILS_ENV=development E2E_LIVE=1 bundle exec rake live_deferred_tools
```

Set `DEEPSEEK_API_KEY` in the process environment first. The task refuses CI,
missing opt-in, missing credentials and other Rails environments before boot;
it does not load dotenv files. Its isolated catalog disables reasoning and caps
each response at 2048 output tokens. Six turns share a USD 2 soft cost stop;
metering can lag in-flight requests, so this is not a hard provider cap.

The ignored `artifacts/deferred-tools/` report retains every observed attempt's
input, output, cache-read, cache-write and cost receipt, including first misses
and failures. It also retains provider-shaped requests rebuilt from accepted
invocations against the unchanged isolated catalog, with tool counts and bytes.
These are reconstructed request diagnostics, not intercepted wire captures.
DeepSeek reports token/cache usage; recorded monetary costs use the configured
catalog rates and are not its actual invoice. The two Runner processes use the
same machine and test file path; this validates routing, not a remote deployment.
The `cold` label means the first turn of a fresh conversation. The task cannot
purge the provider's shared cache, so the observed counters determine whether
that first turn was actually a cache miss.
Compare cache counters together with total input and cost: a smaller reusable
prefix can reduce cache-read tokens while still reducing uncached input.
Review the saved final reply as well as the tool receipt. Earlier local records
with a marker-shaped file body include replies that mistook that text for an
opaque result handle; those records are retained with failed answer checks.
The current fixture uses a natural-language sentence and requires exact reply
equality. An aborted harness run and every successful or failed provider
attempt still count toward campaign spending; do not remove initial misses or
restart the budget when rerunning a corrected diagnostic.
The deterministic `multi_environment` journey independently pins exact schemas,
frozen routes, code-mode exclusion and stable provider tool declarations.

`RAILS_ENV=development E2E_LIVE=1 bundle exec rake live_tool_discovery_smoke`
is a separate, small diagnostic: one eager-direct/deferred read pair per reference
model in `evals/bench.yml`, then one small Python repair pair on DeepSeek Flash.
The eager control removes both discovery accessors, every defer flag and the
discovery guideline paragraph. The normal arm preserves rho's full declaration.
Reads use code mode off; the coding pair enables it without requiring the model
to choose code. Both arms use fresh conversations and the same initial files.

It requires the selected providers' keys in the process environment, retains
catalog reasoning settings, caps each response at 4096 tokens, waits at most
300 seconds per turn and applies a USD 3 campaign soft stop. Each failed receipt
with unknown cost reserves USD 1 of that budget without claiming a charge;
other unpriced receipts stop later cells. Failures remain and are not rerun.
The public tests must remain unchanged; a separate verifier checks the actual
Python result. Reports under `artifacts/tool-discovery-smoke/` separate model
requests, provider attempts, model function calls and expanded Runner tasks.
Counts use the last sealed history by occurrence because provider call ids can
repeat across rounds; interrupted tails are marked incomplete. This is a smoke,
with no repeated samples or cache/latency qualification. It is excluded from
the default gate and `live_sweep`. After a harness interruption,
`E2E_TOOL_SMOKE_RESUME=/absolute/report.json` retains the prior records and spend
while skipping cells that already accepted a Run or have an explicit recorded skip.

## Result-driven DAG

`live_result_dag` asks a real model to author its own async JavaScript code program for five
scenarios: shared dependencies, dynamic filter/fan/reduce, per-item pipelines,
empty selection, and a failed source. It starts an isolated Nexus world and rho
daemon, executes actual runner commands, and inspects their public task graph and
sealed requests. The prompt supplies the command interface and objective, not a
successful program.

Set the provider key in the process environment, then run from `e2e/products/`:

```sh
RAILS_ENV=development E2E_LIVE=1 \
  E2E_LIVE_MODEL=deepseek/deepseek-flash \
  E2E_LIVE_COST_STOP_USD=0.25 \
  bundle exec rake live_result_dag
```

Choose a configured tool-capable model with `E2E_LIVE_MODEL`; it is not limited
to the historical evaluation roster. With no override, text journeys use the
first model in `evals/bench.yml`'s floor tier. The provider segment determines
the required key. For example:

| Model | Provider key |
| --- | --- |
| `deepseek/deepseek-flash` | `DEEPSEEK_API_KEY` |
| `openrouter/z-ai/glm-5.3-flash` | `OPENROUTER_API_KEY` |

Image journeys require an explicit `E2E_VISION_MODEL` with image input. The ACP
client diagnostic also requires `E2E_ACP_CODEX_MODEL` to select an available
delegate model. These are local paid measurements; ordinary regression tests
use synthetic models and never depend on these selections.

`E2E_RESULT_DAG_ONLY=dynamic,pipeline` selects named scenarios; the full set is
`dependencies,dynamic,pipeline,empty,failure`. The diagnostic refuses CI and any
Rails environment other than development. It does not load `nexus/.env` itself.

The cost stop is per scenario and best effort: polling and metering can lag an
in-flight request, so it is not a hard spending cap. Each scenario also has a
420-second patience bound. A scenario failure does not suppress the remaining
scenarios.

For a separate GLM retry, `E2E_RESULT_DAG_EFFORT=low` installs the shipped model
row with only `reasoning.default_effort` changed in that world's temporary
catalog overlay. It preserves rho's entry point and the tool declarations;
it never edits the shipped catalog. Omit the variable for provider defaults.
`E2E_RESULT_DAG_ONLY=pipeline E2E_RESULT_DAG_PIPELINE_CORRECTION=1` runs a separate
correction diagnostic with feedback about serialized discoveries. The exact
feedback is recorded beside the request; it supplies no successful program.
The prompt permits the model to validate JavaScript in its own scratch files.
All fixture business commands must still execute inside the authored workflow;
reading or changing the fixture implementation or private data is prohibited.

Each invocation retains a distinct directory under `artifacts/result-dag/`, with
every task and code attempt, model request, fixture event, cost reading, final
verdict, and sanitized execution logs. Failed invocations are not overwritten by
retries. Artifacts are local diagnostics, not release qualifications; classify
authoring errors, provider failures and kernel failures separately.
The strict verdict retains all attempt failures. Separate assessment fields
record whether the final workflow passed every behavior check, whether the first
generation passed, and whether a later correction passed. Earlier fixture effects
still count, so correction cannot conceal repeated work. An interrupted request
without a usage receipt has unknown cost, even when the current ledger totals are
zero.

The strict scenarios also check requested concurrency and failure-handling
shapes. They measure more than the baseline ability to generate usable
JavaScript: a program may execute and return the correct isolated result while
failing a parallel-placement assertion. Report these dimensions separately;
retain the original strict verdict rather than changing captured failures into
passes. Model tool exposure is the Agent's policy; rho loads its
agent-side code extension by default.

### Runner WebRTC PTY check

`bundle exec rake realtime` explicitly runs signaling and PTY journeys;
they are excluded from default E2E. The WebRTC case builds the optional Runner helper and an
ephemeral loopback TURN fixture using Go (version in the helper's `go.mod`). It exercises
real DataChannel bytes through the existing handler and isolated Nexus. It first selects
host candidates, then reconnects the same PTY with a relay-only answerer while the Runner
remains in auto mode. It also checks control outage, permission recovery and original Stop.
The automatic recovery cases additionally require Docker. They build a small Alpine
fixture and run runner/member/TURN in separate container network namespaces with
container-local iptables. The UDP case (`-n /test_network_loss/`) drops peer-to-peer UDP,
verifies automatic relay selection under the same PTY and claim, then drops TURN traffic
and checks original Stop while a fresh offer waits for an answer.
The TCP and TLS cases (`-n /test_udp_block_automatically/`) each configure only their
selected TURN URL and block all outbound UDP on both peers after initial direct
communication. They verify UDP DROP and TURN-destination TCP traffic counters,
automatic relay recovery, unchanged claim/PTY, fresh input without replay, and Stop
during candidate gathering after a second outage blocks TURN TCP. All cases verify
helper and PTY cleanup.

The TLS fixture exposes only a TLS listener with a temporary certificate. The native
peers trust its public certificate through their container-local `SSL_CERT_FILE`;
the host trust store is unchanged. `-n /test_turn_tls_requires/` proves that the same
TLS endpoint yields no relay candidate without that trust root and does yield one
with it. The peers use the shipped native transport in Linux containers; this does
not qualify browser TURN/TCP/TLS, public Internet NAT, public CA deployment, HTTP
proxies or long-running transport. No host firewall is changed.

The browser TCP case (`-n /test_browser_turn_tcp/` in `realtime_signaling_test.rb`)
loads ICE configuration through the shipped WebUI plugin route. Its browser fixture
sets relay-only ICE policy against a TCP-only local TURN listener; selected-candidate
statistics must report a local relay and `relayProtocol: tcp`. The production terminal
must exchange bytes and input receipts, reopen the original PID/claim, and stop its
owned jobs under output load. This is browser-to-TURN TCP evidence, not a firewall
outage or public-network qualification. The ordinary
production-terminal case is the direct-connection control with empty browser ICE
configuration. Failed journeys capture connection events and receipts before Task
cleanup; captures contain no input/output text in the peer event list.

The browser TLS refusal/recovery case (`-n /test_browser_untrusted_turn_tls/`)
starts on TCP, changes the browser ICE list through the plugin CLI to a TLS-only
listener with an ephemeral untrusted certificate, and reopens the same terminal.
It requires a server-side TLS certificate-rejection alert and no browser relay
candidate. Restoring the TCP list must recover the original shell/claim and retain
Stop cleanup. The host trust store and browser certificate verification are
unchanged. This covers refusal and configuration repair, not a successful browser
TLS session or a public certificate chain.

The successful browser TLS case (`-n /test_browser_turn_tls_reopens/`) uses a
disposable Chromium profile that trusts only the fixture certificate in addition
to the browser's normal roots. The host trust store and certificate verification
remain unchanged. Selected-candidate statistics must report `relayProtocol: tls`
and a `turns:` URL before the same real terminal, reopen and output-load Stop
checks. The browser closes before the profile is deleted. This qualifies the
browser-to-TURN TLS segment; the Runner uses a local host candidate. It does not
qualify an all-UDP-blocked topology, a public certificate chain or public NAT.

The concurrent-work case (`-n /test_browser_terminal_flood_keeps/`) uses a
two-worker pool on one Runner and a browser TCP relay. While `yes` continuously
fills the terminal, an ordinary `read` task on that same executor must complete
through claim/commit and return the file's exact text over the member HTTP API
within a five-second local diagnostic budget. Browser bytes must advance across
the operation. The case repeats this check after viewer reattachment, retains the
terminal's original PID/claim, and stops the terminal and its owned jobs. This
covers spare-capacity Runner work and HTTP control under PTY load; it does not
qualify continuous screen media, saturated worker pools or a production latency SLA.

The output-window case (`-n /test_output_window/`) uses the same isolated network fixture.
It schedules real PTY output before dropping direct UDP, recovers it through automatic TURN
reconnection, then drops TURN UDP during a burst larger than the capture window. It checks
the explicit gap message, duplicate suppression, unchanged claim/PTY and Stop with output
still awaiting consumption. Window age and permission omissions use focused Runner tests.
