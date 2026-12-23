---
title: "First Agent — rho"
description: "Onboard to rho, the default cowork and personal agent shipped with Cybros, across the browser WebUI, CLI, Telegram, and editor ACP."
---

# First Agent: rho

rho is the default agent shipped with Cybros, and for most installations it is the first agent you pair and use every day. It combines an always-on personal assistant with a coding agent held to the capability standard of Claude Code, Codex and OpenCode.

rho is built strictly on Nexus's public APIs: it holds an Agent identity in your Account, pairs through OAuth or API keys, declares its configuration and approval rules through the Agent API, and serves its Local Runner tools on the same application connection. Nothing in Nexus is private to it.

## Four ways to talk to one agent

All four surfaces share one running `rho` daemon, one settings file (`<RHO_HOME>/settings.json`), and durable conversations in Nexus:

| Surface | When to use it | Start with |
| --- | --- | --- |
| **Browser WebUI** | Daily conversations, live steering, answering approvals and questions, reviewing file diffs, managing Presets, Bots, Scheduled jobs and Nexus model lanes | [Conversations](conversations.md) |
| **Terminal CLI (`rho`)** | One-shot or attached `rho run` commands, `--until` test-gated loops, scripting, status checks and host runner control | [First CLI walkthrough](../get-started/first-conversation.md), [Terminal requests](terminal-requests.md) |
| **Telegram** | Mobile or group/topic bots over shared Telegram connections, with per-speaker memory and strict external-audience boundaries | [Telegram](telegram.md) |
| **Code editors (ACP)** | Driving rho directly inside Zed or another Agent Client Protocol editor over `rho-acp` | [Editors (ACP)](editors-acp.md) |

## Onboarding checklist

If you have not installed Cybros yet, complete [Install the stack](../get-started/install.md) first (or [Connect a host installation](../get-started/connect-a-host-installation.md) if Nexus already runs elsewhere). Then walk through these four steps in rho's browser page:

1. **Pair rho with Nexus.** Open rho's URL and click **Connect to Nexus**. On a fresh Nexus installation, create the first Human owner account, then approve rho. Approval connects both rho's Agent identity and its bundled Local Runner on one address.
2. **Add a model provider in the Nexus panel.** While no usable text model exists, rho displays a setup banner on the home screen. Click **Open Nexus model settings** (or open **Settings › Nexus**) to configure an API key, a Codex OAuth subscription, OpenRouter or a local endpoint, and make at least one model visible.
3. **Verify defaults.** If multiple text models are visible, choose your **Default model** (and optional ordered **Fallback models**) under **Settings › Defaults**.
4. **Run your first task.** Start a new conversation in the sidebar, keep permissions on **Ask before changes**, and ask rho to inspect files in its working directory (`/home/runner` in the Docker stack, or `~/.rho/work` on a host installation).

## How rho organizes identities

rho separates reusable configuration from conversational identities:

- **Agent Presets** (**Settings › Agent Presets**) store reusable instructions, model policy, tool selections, MCP exclusions and approval rules. rho seeds **Personal** for your main Personal Superagent and **Peer** for scoped Bots.
- **Main Agent** answers your **Personal Desk** and task threads in the WebUI and CLI, preserving structured index-mode memory across conversations and supporting **Code mode** and **Subagent** toggles per conversation.
- **Scoped Peers (Bots)** (**Channels & Peers › Scoped Peers**) are separate persistent identities bound to concrete ingress destinations such as Telegram group topics, each with its own Home Workspace and history.
- **Subagent roles** (**Settings › Subagent roles**) publish Presets (`worker`, `planner`, `explorer`, `reviewer`, or your own) that Main Agent and Bots can spawn for isolated child tasks.

## Progressive guide path

| Task | Guide |
| --- | --- |
| Start a conversation, steer live work, open a Side branch and review file checkpoints | [Conversations](conversations.md) |
| Choose Ask, Rules or Bypass permissions and answer held approvals or questions | [Approvals and questions](approvals-and-questions.md) |
| Upload or preview files, images and PDFs, and work with MemoryCollections | [Files, images and memory](files-images-memory.md) |
| Switch models, configure fallback chains, change workspaces and select runners | [Models, workspaces and runners](models-workspaces-runners.md) |
| Customize Presets and model inheritance (`Follow the delegator`) | [Agent Presets](agent-presets.md) |
| Manage persistent Bots and temporary Subagent roles | [Agents and bots](sub-agents.md) |
| Automate recurring or delayed work with Scheduled jobs | [Schedules](schedules.md) |
| Enable browser, MCP or terminal plugins, use JavaScript Code mode, or install local packages | [Plugins and code mode](plugins-and-code-mode.md) |
| Connect Telegram bots, ACP editors or CLI loops | [Telegram](telegram.md), [Editors (ACP)](editors-acp.md), [Terminal requests](terminal-requests.md) |
| Diagnose connection, plugin or execution issues | [Troubleshooting](troubleshooting.md) |
