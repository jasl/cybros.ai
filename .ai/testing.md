# Testing Principles

**Applies to:** every project (Minitest specifics apply to Ruby projects; non-Ruby packages apply the same behavior-first durability principles in Vitest / `node --test` / Cargo). Verification scope selection lives in `.ai/ci.md`.

## Behavior-First Unit & Integration Tests

- **Fixtures-first real flows**: use a small canonical fixture world, authenticate through real login/token paths rather than session stubbing, and assert observable domain outcomes (`assert_changes`, `assert_difference`, durable rows/events, HTTP responses) rather than implementation internals.
- **Branch & lifecycle coverage**: cover permitted, denied (`403` vs concealed `404`), validation (`422`), conflict (`409`), and lifecycle-archive states (Workspace archive blocks new admission while active descendants finish; Conversation archive closes new independent inputs while accepted work/approvals/mail complete; explicit Stop/cancel tested separately).
- **Concurrency & lock tests**: use deterministic sequential tests for single-statement SQL/unique-index winners; reserve multi-connection lock/race harnesses (`RowLockTestHelper` + `uses_transaction` keyed by exact test name — rename together!) for multi-statement lock-order pairs (`test/lock_order/*_test.rb`) and ancestor-archive races.
- **Jobs & query hygiene**: null `Current` around `perform_enqueued_jobs` so ambient-context leaks fail immediately; pin query counts (`assert_queries_count` / `assert_no_queries_match`) on hot request/sweep paths; use Rails `travel_to` rather than hardcoded timestamps.
- **Offline synthetic fixtures**: use fictional model refs and deterministic fake transports (`simple_inference` seam in Nexus unit tests; standalone `MockLLM` process in `e2e/support/mock_llm/**`). Keep live-model transcripts and scorecards untracked.

## System & E2E Tests

- **Capybara system tests (`nexus/test/system/`)**: run serially (`PARALLEL_WORKERS=1`) using real user interactions (`click_button`, `fill_in`, `confirm_through_dialog`) across desktop and mobile viewports — never bypass visibility/overlap/disabled checks with synthetic JS `.click()` hacks.
- **Cross-project E2E (`e2e/AGENTS.md`)**: act and assert strictly via public APIs, following exact accepted input/turn/run UUIDs rather than list positions. For ACL/principal changes, prove both allowed access and denied/concealed access while derived work is live. Pin Nexus↔SDK wire shapes via shared `contracts/nexus/v1/*.json` fixtures rather than cross-project source grepping.
