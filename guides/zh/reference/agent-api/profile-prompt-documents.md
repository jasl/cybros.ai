---
title: "提示词文档"
description: "Agent 的 system_prompt 与 summarizer 槽位，以及人类的 persona 槽位：组装轮次所渲染的持久化文档行。"
---

# 提示词文档（Profile prompt documents）

本入口管理归属调用主体自身的提示词槽位：Agent 自身的 `system_prompt` 与 `summarizer` 槽位，以及人类成员自身的 `persona` 槽位。组装轮次如何使用这些槽位详见[提示词组装](prompt-assembly.md)；工作区（房间）层级的 `character` 槽位则位于 [`workspaces/{id}/prompt_documents`](workspaces.md#prompt-documents)。

## 路由 {#routes}

```http
GET /agent_api/v1/profile/prompt_documents
GET /agent_api/v1/profile/prompt_documents/{slot}
PUT /agent_api/v1/profile/prompt_documents/{slot}
DELETE /agent_api/v1/profile/prompt_documents/{slot}
```

这些全部是**当前操作用户自己**的槽位。在默认组装模板（[提示词组装](prompt-assembly.md#slots)）中：
- Agent 持有 `system_prompt`——代表该智能体的自身身份，在由它作为声明档案回答的每一个组装轮次中排在首位编译（始终读取该 Agent 自己的行，绝不读取其人类负责人的行）；
- 人类持有 `persona`——代表这位用户是谁，在该用户发帖提问的每一个工作区、每一个轮次中，紧随工作区 `character` 之后编译（工作区的 `character` 拥有独立管理入口，见[工作区](workspaces.md#prompt-documents)）。
- 此外，Agent 还额外持有一个从不进入常规对话组装模板的槽位：`summarizer`——在该 Agent 回答的所有会话中，当内核模式上下文压缩运行摘要器时（见[会话上下文估算](conversation-context.md#automatic-repair)），读取此槽位正文替代内核默认摘要提示词作为该步骤的原始 `instructions`（槽位为空时使用内核默认文本）。它是**纯正文（CONTENT-ONLY）**槽位：不允许任何宏变量（摘要请求不存在宏数据源，因此与所有槽位一样，出现任何 `{{…}}` 都会按名拒绝），也不支持切换消息角色（传入 `system` 以外的任何 `role` 均返回 `prompt_document_invalid`）；当压缩策略设为 `delegate` 时，没有任何逻辑会读取此槽位。

若请求了当前主体类型无权持有的槽位，接口会在触碰任何数据库行之前按名返回 `prompt_slot_unavailable` 拒绝。槽位名作为 URL 资源路径段传入，写入统一使用 `PUT`：无论是首次创建还是后续更新均为全量替换，`version` 统计写入次数。

- `GET /agent_api/v1/profile/prompt_documents` —— 列出调用方已保存的所有槽位元数据：`{slot, role, bytesize, version, written_at}`。
- `GET /agent_api/v1/profile/prompt_documents/{slot}` —— 返回带原始 `content` 正文的文档（其中的宏变量保持未展开的原始字面形式）。
- `PUT /agent_api/v1/profile/prompt_documents/{slot}` —— 请求体为 `{prompt_document: {content, role?}}`；成功返回 `200` 及更新后的文档。`role` 支持 `system`（默认）、`developer` 或 `user`；每次写入只要省略 `role` 就一律设为 `system`（即使此前保存的文档原本是其他角色也会重置为 `system`）。编译阶段会自动替换 `{{agent}}`、`{{user}}`、`{{workspace}}`、`{{date}}` 与 `{{conversation_kind}}` 五个宏变量，它们的数据源详见[提示词组装](prompt-assembly.md#slots)；出现注册表之外的未知宏名会指明该词并直接拒绝。
- `DELETE /agent_api/v1/profile/prompt_documents/{slot}` —— 删除该槽位文档，返回 `204`。

此接口不经过工作区围栏，直接以调用方自身的 `users` 行加锁串行化。写入文档不会递增任何会话的 `context_revision`，也不会改写已受理的执行快照：后续新发起且解析常驻声明的工作会在捕获瞬间读取最新文档，而携带内联声明的输入则使用其自带的槽位内容。单篇文档大小上限为 64 KiB。
在 `rho` 应用中，每次保存设置或发布声明时，都会通过前文所述的原子配置声明接口将自身的 `work_preset`（`standard` 或 `compact`）、可选的 `base_prompt` 替换文本以及追加的 `custom_instructions` 合并渲染进 `system_prompt`（`base_prompt: null` 使用所选预设底稿，`base_prompt: ""` 使用空底稿）；这些均属于 `rho` 应用层自有设置，并未在 Nexus 档案层引入额外机制。命名 Agent 的提示词正文、人类 `persona` 与工作区 `character` 彼此完全独立；已完成实例化的历史轮次继续保留各自当时捕获的文档。
在 `rho` 的组装轮次中，Nexus 将冻结的所选运行环境渲染为 `user` 角色的前置引导块，而 `rho` 将其应用级上下文作为历史记录之后的 `developer` 角色内联引导块（inline lead）传入；后续轮次通过封存的前导块（preface）原样重放这两者。`rho` 的 `summarizer` 槽位承载其摘要模型所命中的 SDK 适配包行的 `summarizer_prompt`，在同一原子 `PUT` 中同步替换；当适配包行未提供提示词、压缩开关为 `off` 或策略为 `delegate` 时自动清空。开发调试时可在终端运行 `rho prompt show [SLOT]`（`rho-dev`）读取本接口；若需持久化自定义底稿或附加指令，请在 `rho` WebUI 的默认智能体设置页保存——`rho` 不提供单独直接改写或删除底层槽位的子命令，因为其槽位始终在发布声明时由配置统一生成。

## HTTP 响应状态码 {#http-response-status-codes}

| 状态码 | 错误码 | 说明 |
| --- | --- | --- |
| `200 OK` | — | 返回槽位列表、单篇文档，或刚刚写入成功的文档。 |
| `204 No Content` | — | 已删除。 |
| `401 Unauthorized` | `unauthorized` | 凭据缺失、不可用，或不是成员平面凭据。 |
| `404 Not Found` | `prompt_document_not_found` | 该槽位当前未保存任何文档。 |
| `422 Unprocessable Content` | `prompt_slot_unavailable` | 该槽位不属于当前调用主体可持有的类型（例如在此入口访问 `character`、Agent 访问 `persona`，或人类成员访问 `system_prompt`）。 |
| `422 Unprocessable Content` | `prompt_document_too_large` | 文档内容超过 64 KiB 上限。 |
| `422 Unprocessable Content` | `prompt_document_macro_unknown` | 包含注册表之外的未知宏 `{{word}}`，错误消息中会指明该宏名。 |
| `422 Unprocessable Content` | `prompt_document_invalid` | 缺少 `content`、`content` 不是字符串，或 `role` 超出 `system \| developer \| user`（在 `summarizer` 上则为非 `system` 角色）。 |
| `429 Too Many Requests` | `rate_limited` | 常规调用方速率配额或宽泛源 IP 兜底配额已耗尽。 |
