# Backend Rails Principles

**Applies to:** `nexus/`. Shared Ruby style lives in `.ai/repository.md`; mechanical style and layering laws are enforced by `nexus/.rubocop.yml` (`Layout/EmptyLinesAroundAccessModifier: around` — blank line above and below `private`, indented beneath), `nexus/Archspec.rb`, and `nexus/test/code_style/`.

## Layering & Ownership

- **One-way core (`nexus/Archspec.rb`)**: `interface` (controllers, channels, helpers, presenters) → `application` (`app/services`) → `domain` (`app/models`) → `support` (`lib/nexus`, zero `ActiveRecord`/`ActionController`). Models and services enqueue jobs (`app/jobs`) and broadcasts/mailers (`app/mailers`, `app/broadcasts`), never calling `ActiveJob::Base#perform_now` in domain code or running queries in ERB views.
- **Rich models + small trait concerns**: model-specific aspects live under the model's namespace (`app/models/conversation/*.rb`), cross-cutting traits (`EventHost`, `InputHost`, `StoreHost`, `PublicIdentified`, `GuardedStamp`, `AgeReapable`) in `app/models/concerns/`. Target model files under ~200 lines (800-line ceiling on any touched source file); workflow code calls semantic lifecycle methods (`activate`, `archive`, `claim`) rather than writing status columns directly.
- **Justified application services**: introduce a service/PORO (`Conversations::Create`, single public entrypoint, typed keywords or domain records — never `request`/`params`) only when coordinating transactions, locks, or external IO across aggregates; never add thin CRUD/filter wrappers.
  - Expected business branches return explicit values or validation errors, never control-flow exceptions.
  - A namespace needing a shared result defines **one** type carrying domain reason symbols (never HTTP codes): `Result` for a service's own answer, `Outcome` (`Conversations::Outcome`, `Executors::Outcome`) for a plane-shared controller family mapper.
- **Side-effect-free reads**: read/list/status predicates and actions stay lock-free and IO-free (local updater Unix-socket reads in `Admin::DeploymentsController` are the sole bounded IPC exception).
- **Zeitwerk & partials**: rely on Zeitwerk in `app/**` (no manual `require`, no boot/initializer DB queries). Concerns own only ivars they initialize; ERB partials take explicit `locals:` (`<%# locals: (...) %>`) rather than reading controller `@ivars`.

## Closed Internal Shapes & Trusted Values

- Normalize external/wire scalars and hashes once at the ingestion boundary: symbol keys with `fetch` for required internal Hash fields; no `symbolize_keys`, `deep_symbolize_keys`, or `with_indifferent_access` in `app/**` (`from_h` / catalog load in `lib/` normalizes once).
- Inside `app/models` and owned POROs, values from associations, Attributes API, `StoreModel`, enums, `normalizes`, and keyword defaults are trusted — re-probing their class or re-normalizing is a review blocker (`test/code_style/closed_internal_shapes_test.rb`). Keep intentionally opaque agent/provider JSONB payloads opaque.
- Never pass ambient `Current` across execution boundaries (channels, jobs, long-lived POROs take explicit records/IDs).
- Drain loops must state a one-line termination invariant (monotonic progress + bound) and perform no IO while holding row locks.

## Scopes, Validations, And Logging

- **Scopes & callbacks**: name scopes by shape (`for_`, `with_`, `including_`/`preload_`, `order_by_`), never `default_scope`. Callbacks only normalize/transform current-model attributes (`normalizes`); jobs, events, and cross-record effects run after commit.
- **Validations**: pure, lock-free, bounded Active Record validations using symbol keys + I18n; extract shared rules to `ActiveModel::EachValidator` in `app/validators` and cross-field presence/absence to `with_options`.
- **Structured logging**: write single-line `event=<name> key=value` entries via `Rails.logger` (numeric `_s` durations, static keys, zero secrets or user/model text). Swallowed sweep exceptions report once through `Rails.error.report(error, handled: true, context: { event: ... })` (`config/initializers/error_reporting.rb`).
