---
title: External triggers, thread subscriptions, and outbox
description: Idempotent external event intake, thread subscription fan-out, follow-up handback, and ordered channel outbox on the Member API.
---

# External triggers, thread subscriptions, and outbox

Member-plane endpoints (`MemberBearer`) for proactive Always-On and multi-source agent connectors. External events enter once per `(workspace, source_key, external_id)`, fan out across subscribed Conversations, support out-of-scope follow-up handback to a router Conversation, and deliver outgoing replies in strict per-`(conversation, channel_key, thread_key)` FIFO order with exponential backoff.

## Routes

```text
POST   /agent_api/v1/workspaces/{workspace_id}/triggers
POST   /agent_api/v1/workspaces/{workspace_id}/triggers/{trigger_id}/handback
GET    /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/thread_subscriptions
POST   /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/thread_subscriptions
DELETE /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/thread_subscriptions/{subscription_id}
GET    /agent_api/v1/workspaces/{workspace_id}/outbox_messages
POST   /agent_api/v1/workspaces/{workspace_id}/outbox_messages
POST   /agent_api/v1/workspaces/{workspace_id}/outbox_messages/claim
POST   /agent_api/v1/workspaces/{workspace_id}/outbox_messages/{outbox_message_id}/settlement
```

## Ingest trigger

### Endpoint

`POST /agent_api/v1/workspaces/{workspace_id}/triggers`

### Request

JSON body under `trigger`: `source_key`, `external_id`, `thread_key`, `text`, optional `actor_id`, `actor_kind` (`human | bot | system`), `addressed` (boolean), `delivery_mode` (`steer | steer_now | queue`, defaulting to `steer` on active human triggers so mid-run loops receive the follow-up at their next checkpoint), `payload` (object), `router_conversation_public_id`, and `model`.

### Response

Returns `outcome` (`stored | duplicate`), `trigger`, `fanned_out_conversation_public_ids`, and `routed_conversation_public_id`. Intake commits the trigger and its deliveries together. Disposition and recipient IDs include only conversations the caller can currently read, including on replay and handback.

### Status codes

`201` first ingestion, `200` duplicate replay, `400` invalid scalar, `403` insufficient Workspace standing, `404` missing Workspace or router Conversation, `409` conflicting conversation state, `422` refused input.

## Hand back trigger

### Endpoint

`POST /agent_api/v1/workspaces/{workspace_id}/triggers/{trigger_id}/handback`

### Request

JSON body under `handback`: `conversation_public_id`, `reason`, and optional `router_conversation_public_id`, `model`.

### Response

Returns `{ "queued": true | false, "disposition": { ... } }`. If the last owner supplies a router, its input must be accepted before ownership is released. A refused delivery preserves the subscription and can be retried.

### Status codes

`200` processed, `400` blank reason, `403` not writable, `404` unknown trigger or Conversation, `409` conflicting router state, `422` refused router input.

## Thread subscriptions

### Endpoint

- `GET /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/thread_subscriptions`
- `POST /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/thread_subscriptions`
- `DELETE /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/thread_subscriptions/{subscription_id}`

### Request & Response

`POST` accepts `thread_subscription: { source_key, thread_key, mode }` (`active | context_only`). Human triggers on `active` subscriptions append runnable `direct_reply` inputs (waking idle/completed Conversations directly); `bot`/`system` triggers and `context_only` subscriptions append passive `message` context.

### Status codes

`200` list or idempotent update, `201` created, `204` deleted, `403` not writable, `404` missing Conversation or subscription, `422` validation failure.

## Outbox messages

### Endpoint

- `GET /agent_api/v1/workspaces/{workspace_id}/outbox_messages`
- `POST /agent_api/v1/workspaces/{workspace_id}/outbox_messages`
- `POST /agent_api/v1/workspaces/{workspace_id}/outbox_messages/claim`
- `POST /agent_api/v1/workspaces/{workspace_id}/outbox_messages/{outbox_message_id}/settlement`

### Request & Response

`POST .../outbox_messages` requires `Idempotency-Key` and accepts `outbox_message: { channel_key, thread_key, body, purpose, conversation_public_id, metadata }`. `GET` inspects due unblocked `pending` rows without side effects; `POST .../outbox_messages/claim` accepts `claim: { channel_key, limit, lease_seconds }` (1–300s, default 30s) and atomically claims unblocked head rows under `FOR UPDATE SKIP LOCKED` so concurrent connector workers do not double-send. `POST .../settlement` accepts `settlement: { action, error, reason }` (`sent | failed | dropped`, where `failed` backs off from 5s to 300s and `dropped` records `channel_gone | channel_ignored | withdrawn | delivery_uncertain`).

Conversation-scoped messages require read access to list and write access to claim or settle. Deleting the conversation also deletes those messages. A connector records `delivery_uncertain` when the external service may already have accepted a send. That receipt ends automatic retries.

### Status codes

`201` enqueued, `200` listed, replayed, or settled, `400` missing `Idempotency-Key` or invalid settlement action, `403` not writable, `404` not found, `422` validation failure.
