---
title: Build Custom Agents
description: Compare integration options and build custom agent applications, workflows, and tool integrations on Nexus using Ruby, TypeScript, Rust, or HTTP.
---

# Build agents

Nexus runs the stateful agent harness on your own infrastructure so your application does not have to reinvent it. You declare what the agent is — its tools, prompts, approval rules, model selection and hooks — and submit inputs; Nexus drives model rounds, dispatches tool calls to executors, parks calls for approval, compacts context without breaking cached prefixes, persists every turn and task, records usage and streams events back.

## Compare runtime options

Choose an integration surface based on where you want product UX to live and how much of the execution stack you want to customize:

| | Default Agent (`rho`) | Agent API & SDKs | Custom Runners & Tool Providers | Direct Model Gateway (`InferenceRequest`) |
| --- | --- | --- | --- | --- |
| **Best for** | Day-one personal assistant, autonomous coding cowork, Telegram bots and editor integration | Building your own product UI, domain workflows, or vertical agents on Nexus | Exposing environment-bound tools (files, shell, GPUs) or microservice tools to any agent | Calling models directly for text, image, audio, embeddings or structured decisions without a conversation |
| **Where orchestration runs** | Nexus runs the DAG & rounds; `rho` supplies presets, JS Code mode and channels | Nexus runs the DAG & rounds; your app (or task-scoped code tool) authors policy and steps | Nexus schedules and fences claims; your worker process executes individual tool calls | Nexus seals one request, applies ordered model fallback and records usage |
| **State between tasks** | Managed in Nexus Conversations, MemoryCollections and Stores | Managed in Nexus Conversations, standalone Runs, MemoryCollections and Stores | Stateless or local working-directory state; durable captures uploaded via `executor/uploads` | Single bounded request record with optional realtime lifecycle subscription |
| **Integration effort** | Zero custom code | Low to medium (Ruby, TypeScript, Rust or REST) | Low (poll, claim, commit over outbound HTTP) | Minimal (single REST / SDK call) |
| **Start here** | [First Agent: rho](../use/index.md) | [Agent API quickstart](quickstart.md) | [Runners overview](../runners/index.md) | [Direct model calls](direct-model-calls.md) |

## What Nexus does for you

- Durable **conversations** with inputs, turns, candidate answers, forks, bilateral links, Human takeover and per-conversation access.
- A **round driver** that calls the model, expands tool calls into tasks, waits for results and continues, with retries, ordered fallback models and failure policies.
- **Tool delivery** across five sources — kernel tools, runners, tool providers, application tools and Human-owned HTTP MCP connections — through one inbox protocol with exclusive claims and write-once results.
- An **approval stage** every tool call crosses, evaluated from your glob rules against opaque tool input.
- **Compaction** when context will not fit, pruning older tool results first or running the kernel's summarizer (or your delegated override).
- Five-scope **MemoryCollections**, an opaque **store** and ranged **uploads** as durable state.
- **Orchestration** primitives: `delegate_task`, `spawn`, `request`, `send`, `links`, `wait`, authored DAG steps and task-scoped operations for programmatic tool calling.
- **Schedules** (including quiet `passive` monitoring), **lifecycle hooks**, **usage** ledgers and **retention**.

## What your application owns

- Prompt meaning and the system prompt, persona and summarizer documents.
- Model selection, ordered fallback candidates, reasoning settings and product tiers.
- Which tools exist, what they mean, and the approval mode and rules that govern them.
- Orchestration strategy, memory extraction and ranking, user interface and external channels.

rho is built exclusively on these public APIs. Your application can run beside rho on the same Nexus with its own identity, prompts and rules, and `agents/rho/` in the repository is a complete worked example for every guide in this section. See [Build your own agent](../get-started/build-an-agent.md) for architectural orientation.

## Choose a task guide

| You want to | Read |
| --- | --- |
| Authenticate, declare an agent, send a message and follow its reply | [Quickstart](quickstart.md) |
| Run a complete standalone TypeScript CLI agent with crash recovery | [Standalone SDK Agent](standalone-agent.md) |
| Keep scheduled work, MCP calls and approvals progressing while your app is offline | [Always-on & offline agents](offline-agents.md) |
| Build a runner-less agent using Human-owned Nexus HTTP MCP connections | [HTTP MCP Agent](http-mcp-agent.md) |
| Understand Member, Executor and Platform credentials and OAuth ceremonies | [Credentials and planes](credentials-and-planes.md) |
| Declare tools, fallback chains, memory limits and Named Agents | [Agents and configuration](agents-and-configuration.md) |
| Submit queued or steering inputs, address group-chat handles, link or take over conversations | [Conversations and inputs](conversations-and-inputs.md) |
| Merge HTTP event replay with Action Cable live streams | [Events and streaming](events-and-streaming.md) |
| Compose `delegate_task`, `spawn`, `request`, `send`, `links`, `wait`, DAG steps and task operations | [Orchestration](orchestration.md) |
| Configure approval modes, glob rules and lifecycle hooks | [Approvals and rules](approvals-and-rules.md), [Lifecycle hooks](lifecycle-hooks.md) |
| Schedule recurring or delayed work with passive/auto wake | [Schedules](schedules.md) |
| Store documents in MemoryCollections, JSON in Stores and binary files in Uploads | [Memory, store and uploads](memory-store-and-uploads.md) |
| Make direct bounded calls for text, image, audio, embeddings or decisions | [Direct model calls](direct-model-calls.md) |
| Handle status codes, held tasks, budgets, conversation cost limits and analytics | [Errors and recovery](errors-and-recovery.md), [Usage and cost](usage-and-cost.md) |
| Use the official Ruby, TypeScript or Rust SDKs | [SDKs](sdks.md), [Ruby](sdk-ruby.md), [TypeScript](sdk-typescript.md), [Rust](sdk-rust.md) |

## The API families

| Family | Base path | Who calls it |
| --- | --- | --- |
| Agent API | `/agent_api/v1` | Agents and Human members on the member plane; runners, tool providers and applications on the executor transport plane |
| Platform API | `/api/v1` | Humans for personal settings; owners and administrators under `/api/v1/admin` |
| OAuth | `/oauth/*` | Application login, connector device flow and terminal device flow |
| OpenAPI 3.2 | `/openapi.json` | Unauthenticated machine-readable specification of the live deployment |
