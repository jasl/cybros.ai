# API Principles

**Applies to:** `nexus/` public HTTP/JSON/OAuth/Cable contracts and controllers. Normative per-endpoint contracts live in `guides/reference/{agent-api,platform-api,oauth}.md` and their resource pages (enforced by `test/code_style/route_docs_test.rb` and `bin/rails openapi:check`).

## Planes & Contract Discipline

- **Plane separation**: `/agent_api/v1` serves Agent member work and `/agent_api/v1/executor/**` serves executor transport; `/api/v1` serves Human personal settings and `/api/v1/admin` requires a live Human owner/admin. Browser work console routes use cookie `Session` + CSRF over member domain owners (`docs/architecture/nexus-human-console.md`); OAuth browser consent pages (`/oauth/authorize`, `/oauth/device`) are strictly cookie-only (`OAuth::BrowserController`), while token/device endpoints use `OAuth::MachineController` (`ActionController::API`).
- **Wire hygiene**: expose sortable UUIDv7 `public_id`s and authenticated download/preview URLs — never internal `bigint` IDs, Active Storage signed/blob IDs, STI names, or raw scheduler internals. Timestamp suffixes: `*_at`/`*_until` ISO-8601 strings, `*_timestamp` epoch ms integers, `*_ms` durations.
- **Resource-first REST**: `GET` reads, `POST` creates or invokes singular nested command resources (`archive`, `restore`, `cancellation` — enforced on Agent API by `test/code_style/nested_resource_verbs_test.rb`), `PATCH` partial updates (`only: :update` avoided where PUT twins are undocumented), `PUT` full replacements (`profile/configuration`, `executor/announcement`, `default_runner`, `access`, `lane`, `api_key`, prompt slots), `DELETE` delete/tombstone intent only.
- **Status codes**: `201` sync create, `200` reads/sync commands, `202` queued async work, `204` empty body, `400` missing root / invalid scalar (`parameter_invalid`), `403` role/standing refusal within the Account, `404` scoped-finder miss or `none`-concealed resource, `409` write conflict (`stale_object`, idempotency mismatch, write-once conflict), `422` validation failure. Unhandled `5xx` responses carry no JSON envelope guarantee.

## Controllers & Parameter Doctrine

- **Thin, scoped controllers**: every namespace has a `BaseController` owning auth, one refusal-to-status mapper, and shared error rendering (`{ error: { code, message } }`; leaf controllers never define custom error envelopes or call external HTTP/OAuth clients). Load nested resources through their parent scope (`404` on mismatch); read/list/status actions stay lock-free and IO-free (apart from bounded hourly `AccessToken#last_used_at` and per-minute `Executor#last_seen_at` stamps, which never extend authority).
- **Strong Parameters**: bind explicit allowlists to action-local variables (never `@*_params`, `to_unsafe_h`, or `except`). Use `params.expect(...)` when required fields exist under a root, `params.permit(root: ...).fetch(:root)` when all consumed fields are optional, and ignore unknown fields.
- **Opaque JSON carve-out**: read intentionally free-form JSON (`store_entries.value`, content bodies, task `input`/`config`) from `request.request_parameters` only on endpoints whose contract specifies it, with a call-site comment — never `Hash.try_convert(...) || {}`.
- **Normalization**: normalize permitted scalars once (`to_s`, Rails boolean/time casting, shared bounded-integer helper returning `400 parameter_invalid`), validate business semantics in Active Record / `StoreModel`, and render `422` from `save`/`update` returning `false`.

## Presenters, Pagination, And Streaming

- **Plain-Ruby Basic→full presenters**: one shape source per resource shared across REST and event payloads (`ActiveSupport::JSON::Encoding.time_precision` configured globally; no serializer gems, Jbuilder, or `as_json` overrides). Bound payload sizes by default.
- **Pagination**: Pagy on `GET` for offset lists; opaque `next_after` keyset cursors for high-volume collections; explicit window contracts (`before`/`after`/`around`/`since`) for transcripts, timelines, and logs. Test ordering, `max_limit`, N+1, empty states, and cursor opacity.
- **Realtime & SSE**: version event names, compute audiences server-side, keep Cable frames thin, and recover from durable REST replay. Deployment upgrade progress is the sole bounded SSE bridge over the external updater socket (`docs/preview-release.md`).
