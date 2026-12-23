# Nexus prompt assembly, reasoning replay, memory, and compaction

This internal contributor reference covers context assembly, prompt-cache prefix stability, reasoning replay, attachments, `MemoryCollection`s, and compaction in `nexus/`. Public contracts live under [`guides/reference/agent-api/`](../../guides/reference/agent-api.md) (`prompt-assembly.md`, `conversation-memory.md`, `memory-collections.md`, `uploads.md`).

## Prompt assembly and prefix stability

- Three prompt mechanisms: `raw` (caller supplies full messages + wire `instructions`), `assembly` (compiles the Agent's `PromptTemplate` over closed blocks `slot | inline | memory | skills | lead | tail | history | input` and single-pass `{{agent|user|workspace|date|<var>}}` macros), and `default` (`PromptTemplate::DEFAULT`: `[system_prompt][character][persona][memory][skills][history][inline lead][inline tail][input]`).
- `BudgetAllocator` funds required block floors ahead of `history` (reserving `min(32k, 12.5%)` answer room on hard/shared windows); window overflow arms compaction rather than silently truncating blocks. `POST …/context_estimate` (`render: true`) uses the exact same principals and `ContentBodies::Measure` as live dispatch. Standalone runs seal their compiled seed once at creation with no timeline reads at scheduler time.
- Context grows strictly at the tail over immutable `Fragment`-backed `ContentBody` entries (`ContentBodies::Replace`). Dynamic per-turn material (per-poster persona, date macros, changing environment hints) belongs after the stable cache breakpoint. Matching leading segments of an answerer's own in-window `preface` are laid once rather than repeated.
- `Nexus::PromptCache::RequestKind` assigns prompt-cache tiers: mainline Conversation replies/regenerations get 1h + tail; branches, spawned subagents, standalone runs, and `InferenceRequest`s get 5m + tail; summarizers get none. Pin prefix byte stability in `ModelRequests::BuildTest`.

## Reasoning replay and attachments

- Default reasoning replay is `all`. Native signed/encrypted reasoning blocks replay in position when the target model/provider accepts them; on cross-model/provider switches (or direct Claude downgrades), `ReplayLadder` / `ClaudeHandoff` carries provider-supplied readable summaries where available and never leaks raw reasoning, encrypted state, or signatures into portable text. A no-tool continuation on the same route retains wire `tools` under `tool_choice: none` so cached prefixes and reasoning signatures stay valid.
- Displayed context occupancy comes from the last provider `UsageRecord`, never local token recounting.
- `UploadIngest` serves member and executor uploads (`ContentUpload` wrapping one immutable Active Storage blob, streamed with HTTP `Range`). Native multimodal placement supports images, audio, and `application/pdf` where declared by the target model; unsupported files (and post-compaction summaries) emit `nexus://uploads/{public_id}` index lines so active tool claimants can stream bytes via `Claim-Token`.

## Memory collections, bindings, and skills

- `MemoryCollection` owns `MemoryDocument` pointers to immutable `MemoryDocumentVersion`s (bounds: 64 docs/collection, 64 KiB/doc, 16 bindings). Each collection belongs to one `User`, `Workspace`, `Conversation`, or `(Agent User, Speaker)`. User/Workspace/Conversation defaults allocate on owner creation; Agent/Speaker defaults allocate on accepting writes or explicit commands, never on `GET`/preview.
- `memory_context.bindings` resolves relative scopes or exact `collection_public_id`s at turn/run acceptance and freezes captured collection UUIDs and access ceilings onto the `Variant`/`Run` (`memory_context_limit` on `AgentConfiguration` narrows by natural scope/access only).
- Collection Archive is read-only everywhere; Delete is terminal immediately without stopping Runs or scanning consumers. Fork copies live/archived Conversation-owned collections with new UUIDs while preserving deleted-default tombstones.
- Conversation-path document mutations require `expected_collection_public_id` (refusing changed binding targets with `409 stale_object`); collection metadata/lifecycle uses `lock_version`; documents use UUID/version preconditions. A Workspace `nexus.memory` tool-provider override serves relative-scope model verbs and blocks ordinary Workspace/Conversation kernel collection content with `memory_overridden`.
- Skills resolve across announced Agent documents → Agent → Workspace → Speaker → explicit Human collections (Conversation-owned skills are invalid), freezing exact document selection at load. Stores (`store_entries`) remain opaque namespaced JSON KV and never inject into prompts.

## Compaction

- One kernel-scheduled repair serves mid-turn rounds and between-turn history, armed only when a request will not fit (`usage` check, lane `wall`, provider `overflow`) or via explicit manual `compact`.
- Before summarizing, `Prune` marks older consumed tool results outside the keep-recent tail when net savings cover the overshoot; manual compaction always summarizes.
- Summaries serialize tool calls as pointers + byte sizes with the fixed no-data-values instruction so the model rereads needed sources; mid-turn summaries stay inside the repaired Turn without clearing unconsumed current-fan results. Delegated Agent summarizers park on the Agent's inbox and fall back once to the kernel summarizer (`summarizer` prompt document or default text; unavailable under `raw`) on expiry.
