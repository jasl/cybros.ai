---
title: 外部触发、线程订阅与外发信箱（Outbox）
description: Member API 上的幂等外部事件接入、线程订阅扇出、超范围追问退回（handback）与严格保序外发队列。
---

# 外部触发、线程订阅与外发信箱（Outbox）

面向常驻主动式 Agent 与多源渠道连接器的成员平面接口（`MemberBearer`）。外部事件按 `(workspace, source_key, external_id)` 幂等去重，向订阅了对应外部线程的会话自动扇出，支持超出职责范围时通过 `handback` 退回路由会话，并按 `(conversation, channel_key, thread_key)` 严格保序及指数退避投递外发消息。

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

## 接入外部触发（Triggers）

- `POST /agent_api/v1/workspaces/{workspace_id}/triggers`：提交 `trigger: { source_key, external_id, thread_key, text, actor_id, actor_kind, addressed, delivery_mode, payload, router_conversation_public_id, model }`（`delivery_mode` 支持 `steer | steer_now | queue`，人类主动触发默认 `steer`，在会话运行中可在下一轮工具检查点即时纠偏）。首次写入返回 `201`，同键重放返回 `200`（`outcome: "duplicate"`）。
- `POST /agent_api/v1/workspaces/{workspace_id}/triggers/{trigger_id}/handback`：提交 `handback: { conversation_public_id, reason, router_conversation_public_id, model }`，释放当前会话对该人类追问的所有权，当无其他订阅会话持有时自动转交路由会话评估。

## 线程订阅（Thread subscriptions）

- `GET / POST /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/thread_subscriptions`
- `DELETE /agent_api/v1/workspaces/{workspace_id}/conversations/{conversation_id}/thread_subscriptions/{subscription_id}`

`mode` 支持 `active`（人类消息直接投递 `direct_reply` 唤醒或恢复已完结工单会话；`bot`/`system` 消息仅作为被动上下文 `message` 落库）与 `context_only`（仅接收被动上下文）。

## 保序外发队列（Outbox messages）

- `GET /agent_api/v1/workspaces/{workspace_id}/outbox_messages`：无副作用只读查看当前到期且未被同会话前序消息阻塞的待发消息。
- `POST /agent_api/v1/workspaces/{workspace_id}/outbox_messages/claim`：提交 `claim: { channel_key, limit, lease_seconds }`（租约 1–300 秒，默认 30 秒），通过 `FOR UPDATE SKIP LOCKED` 原子认领队头待发消息，防止多连接器并发重发。
- `POST /agent_api/v1/workspaces/{workspace_id}/outbox_messages`：携带 `Idempotency-Key` 入队外发消息（`purpose` 支持 `acknowledgement | answer | result | attention | message`）。
- `POST /agent_api/v1/workspaces/{workspace_id}/outbox_messages/{outbox_message_id}/settlement`：回报投递结果（`sent`、`failed` 按 5s..300s 指数退避重试、或 `dropped` 记录 `channel_gone | channel_ignored | withdrawn | delivery_uncertain`）。

触发事件与输入在同一事务中提交。重放和交回响应只列出调用者当前可读的对话。路由输入被拒绝时，原订阅继续持有事件。查询对话发件箱需要读取权限，领取和结算需要写入权限。对话删除时会一并删除其发件箱消息。`delivery_uncertain` 表示外部服务可能已收件，连接器停止自动重发。
