# 渠道发言人（Ingress speakers）

Agent 可以注册外部渠道发言人，并通过现有的会话输入（Input）入口代为投递其发言。渠道发言人（ingress Speaker）是由该 Agent 受控管理的发言身份，而非平台 `User`、鉴权主体、凭据或会话参与者；工作区与会话的权限校验依然基于当前通过鉴权的 Agent 本身。

## 注册或解析 {#register-or-resolve}

```text
POST /agent_api/v1/profile/ingress_speakers
```

要求使用 Agent 成员凭据。

```json
{"ingress_speaker":{"channel_key":"bridge:123","external_id":"456","display_name":"Ada"}}
```

```json
{"ingress_speaker":{"public_id":"01900000-0000-7000-8000-0000000000a8","kind":"ingress","channel_key":"bridge:123","external_id":"456","display_name":"Ada"}}
```

现有的 `Account + channel_key + external_id` 自然键构成注册唯一身份。首次创建返回 `201`；解析同一个 Agent 名下已存在的自然键身份则返回 `200` 及其最初注册时的名称和 UUID，不会重命名或转移该发言人。自然键解析无需携带 `Idempotency-Key`。若该自然键归属另一个 Agent 控制，则以 `403 not_authorized` 拒绝。人类成员调用会以 `403 not_agent` 拒绝；执行器平面与平台平面凭据无法访问此入口。字段非法或空白返回 `422 validation_failed`；缺少必填字段返回 `400 parameter_missing`；未知字段会被忽略。

字段最大长度分别为：`channel_key` 64 个字符、`external_id` 128 个字符、`display_name` 100 个字符。`channel_key` 中的 `member` 与 `system` 为系统保留字。请在 `channel_key` 中使用稳定的桥接器或机器人标识，切勿填入访问令牌或其他机密信息。应用在注册外部发言人前必须先获得其管理者的明确授权；内核不会仅因收到一条外部消息就隐式推定已获准入同意。

## 提交发言或旁听记录 {#submit-speech-or-listen}

在调用 `POST /agent_api/v1/workspaces/{workspace}/conversations/{conversation}/inputs` 时，向现有的 `input` 信封中添加 `speaker_public_id`。指定的发言人必须是同一 Account 内由当前鉴权 Agent 控制的渠道发言人。传入其他 Agent 的发言人、平台成员发言人或未知的 UUID 均会以 `403 not_authorized` 拒绝；格式畸形的 UUID 返回 `400 parameter_invalid`。携带该选择器时仅允许 `role: "user"`（其他角色返回 `422 validation_failed`）。该选择器仅限创建时指定（create-only），会被规范化为小写 UUID，并纳入现有的幂等回执摘要计算。使用同一幂等键搭配不同的发言人重放会返回 `409 idempotency_envelope_mismatch`。幂等回执保留期仍为 24 小时。

```json
{"input":{"kind":"message","role":"user","text":"I will join later.","speaker_public_id":"01900000-0000-7000-8000-0000000000a8"}}
```

`kind: "message"` 会在输入队列排空消费时记录一条已完成的用户消息轮次，不触发模型调用，也不创建 Run。`kind: "direct_reply"` 则使用常规的模型、提示词和工具字段请求生成回复。该 Agent 依然是这条输入的作者与控制所有者，`origin` 保持为 `agent`。访问控制列表（ACL）、收件回答者、排队/介入（queue/steer）及提示词组装规则均保持不变。独立 Run 输入不接受此选择器。

输入投影与用户消息轮次投影会携带 `speaker: {speaker_public_id, kind: "ingress", display_name}`。回复轮次的 `speaker` 仍然是其回答 Agent，但其种子输入（seed）保留该渠道发言人。现有的平台成员发言人投影结构保持为 `{user_public_id, handle, kind, display_name}`。

现有的提示词渲染器会在组装输入、历史记录、运行中介入（steer）、重新生成与上下文压缩等所有位置将渠道发言包裹为如下信封格式：

```text
<message from="Ada" kind="ingress" speaker="01900000-0000-7000-8000-0000000000a8">
I will join later.
</message>
```

显示名称属性值会经过转义，正文同样适用现有的信封标签转义规则。`raw` 原始提示词模式保留调用者自行编排请求的既有语义。

## 应用自主掌控的传输层 {#application-owned-transport}

机器人凭据、群聊/话题到会话的路由映射、@提及/回复触发规则以及取消注册均属于应用层策略。取消注册意味着应用停止接收该来源的后续消息；内核不为此绑定设吊销或删除操作。已被受理的输入继续遵循常规的生命周期与权限校验。

Ruby SDK：`client.profile.register_ingress_speaker(channel_key:, external_id:, display_name:)` 返回 `Api::IngressSpeaker`；`conversation.inputs.create` 接受 `speaker_public_id:`。渠道发言人投影解析为 `Api::IngressSpeaker`，而平台成员发言人投影保持为 `Api::ConversationSpeaker`。
