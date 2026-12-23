# Code review precedents and non-findings

This internal reference records concrete historical review precedents and rejected design shapes across Cybros so [`.ai/review.md`](../.ai/review.md) and [`.ai/boundaries.md`](../.ai/boundaries.md) remain concise. Cite the underlying rule in `.ai/` when reviewing; consult these cases when a recurring edge case comes up.

## Rejected design shapes (concrete negative examples)

- **Framework shadow state (`ImmutableFile` anti-pattern)**: never add parallel attachment models, reference counters, release timestamps, or reconciliation sweeps over facts PostgreSQL FKs and Active Storage blobs already own. Use immutable blobs, `ContentUpload`, unique `content_body_uploads` joins, and orphan reapers using `WHERE NOT EXISTS`.
- **Runtime proof theater**: local git SHAs, `WIRE_REVISION` constants, capture-currentness digests, or host MAC/serial/inode checks cannot prove a remote provider's behavior or guard against the deployment's own trusted operator. Supply-chain integrity belongs at release/install time.
- **Over-engineered synchronous authority cuts (`ModelInvocation` bulk cancel)**: when a rare lifecycle/ACL verb cuts authority via one indexed guarded `UPDATE` on owning rows, do not split it into keyset cohorts, `pg_temp` winner tables, or progress ledgers merely to demonstrate boundedness; move collateral child convergence (`Attempt`s, events) to bounded recurring jobs instead.
- **`StateFile::PublishedError` directory fsync**: in `rho`'s local `StateFile`, a successful atomic `rename`/`link` followed by a failed directory `fsync` means the credential/state is already published and must not be retried; do not pre-open directory descriptors solely to avoid that labeled state.
- **`SolidQueue::Job.clear_finished_in_batches`**: upstream's hourly self-draining 500-row delete without cross-batch cursors is an accepted framework-maintenance exception, not a precedent for application-owned corpus drains.

## Established non-findings in automated / human reviews

Do not raise blockers or request defensive code for these verified non-issues unless a new explicit contract is violated:

1. **Out-of-range JSON numeric literals (`1e400`)**: rejection or normalization by standard Rails/PostgreSQL JSON parsing on unsupported numeric literals that roll back cleanly is not data corruption; do not add raw-token pre-parsers.
2. **Dynamic-language value semantics**: shallow `.freeze` on Ruby `Data.define` / value objects without deep-freezing nested strings/arrays, or collapsing a missing optional key with explicit `nil`, is normal Ruby unless a reachable mutation bug crosses an isolation boundary.
3. **Unhandled server/proxy `5xx` media types**: reverse proxies and unhandled crashes may return HTML or empty `5xx` bodies outside JSON error envelopes; clients must tolerate non-JSON `5xx`s, and servers never add catch-all rescues just to wrap `500`s as JSON.
4. **Exceptional collision `500`s on rare admin verbs**: rare concurrent overlaps among user suspension/removal, steward transfer, workspace ownership transfer, or executor registration that deadlock/abort and roll back 100% cleanly without partial state or irreversible effects do not need extra locks or friendly error codes.
5. **Request-start authority on rare admin cuts**: if an actor held valid authority at request start and the resulting mutation is equivalent to the mutation-first serial order while the dominant fence (`authority_generation`, `managed_resource_shutdown_generation`, `credential_epoch`) blocks subsequent calls, do not demand extra row locks or final re-reads just to order commit timestamps.
6. **Coarse clock skew on long TTLs**: comparing an app-written timestamp against DB time on a 24-hour idempotency/retention window is fine; exact `DatabaseClock` (`clock_timestamp()`) is reserved for strict short-window winners (task park/claim deadlines).
7. **Full-row reads of bounded JSONB**: loading full Active Record rows (including bounded metadata/config JSONB) is the house default until representative profiling proves a bottleneck.
8. **Bounded diagnostic/statistical columns without a current UI reader**: intentionally captured bounded metrics do not become dead code merely because no current screen renders them.
9. **Unpromised Ractor or manual console graph construction**: Ractor safety applies only where explicitly promised; tests or `rails console` bypassing an association with `Child.create!` is not a production vulnerability unless a reachable API/job path can do so.
10. **Synthetic test secrets in local test logs/screenshots**: locally generated test tokens in isolated test output are not secret leaks (committing or logging real credentials remains a blocker everywhere).
