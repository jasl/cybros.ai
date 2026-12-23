# 个人画像（Persona）

每位已认证的人类成员拥有一份 `persona` 提示词文档。管理这些个人设置无需管理员角色。该文档与暴露在该人类成员档案（member profile）上的文档为同一份记录，并会在该人类成员及其名下 Agent 的提示词组装过程中生效。它既不会编辑 Agent 自身的 `system_prompt`，也不会改变 Agent 的执行策略。

```http
GET    /api/v1/persona
PUT    /api/v1/persona
DELETE /api/v1/persona
```

请使用人类 `platform` 令牌或 API Session Bearer 进行认证。已登录的浏览器 Cookie 可用于读取，但变更操作必须使用 Bearer 凭据。成员平面与执行器平面的凭据无法在此平面通过认证。该路由始终作用于当前已认证的人类成员，不接受任何用户、Agent 或 Workspace 选择器。

`PUT` 会整体替换整份文档：

```json
{"prompt_document":{"content":"I prefer concise explanations.","role":"system"}}
```

`content` 为必填项，允许为空字符串，受现有的 64 KiB 提示词文档大小上限约束。`role` 为可选项，默认为 `system`，同时支持 `developer` 和 `user`。提示词宏使用与其他[提示词文档](../agent-api/profile.md)相同的注册表与校验规则。未知字段会被忽略。

`GET` 与成功的 `PUT` 均返回 `200`：

```json
{"prompt_document":{"slot":"persona","role":"system","bytesize":30,"version":1,"written_at":"2026-10-07T00:00:00.000Z","content":"I prefer concise explanations."}}
```

整槽写入在所属人类成员维度上串行化并递增 `version`，采用最后写入胜出（last-write-wins）语义。不支持条件版本号输入、历史版本记录、幂等键或独立的画像身份。后续新组装的轮次会读取最新文档；已封存（sealed）的请求则保留其原始字节内容。

`DELETE` 返回 `204`。对不存在的文档执行 `GET` 或 `DELETE` 会返回 `404 prompt_document_not_found`。非法的 `content` 或 `role` 返回 `422 prompt_document_invalid`，未知提示词宏返回 `422 prompt_document_macro_unknown`，内容超出大小限制返回 `422 prompt_document_too_large`；所有被拒绝的写入均保留当前已有文档不变。认证失败返回 `401 unauthorized`。

Ruby SDK 提供 `platform_client.persona.read`、`platform_client.persona.write(content, role: "system")` 与 `platform_client.persona.delete`。读取和写入返回常规的强类型 `CybrosAgent::Api::PromptDocument`；删除返回 `nil`。
