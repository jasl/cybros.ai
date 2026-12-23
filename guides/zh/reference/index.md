# 参考总览

本节汇总使用指南所涉及的规范契约速查表。指南解释“如何完成某项任务”；本节各页完整列出系统中存在的契约定义。

| 页面 | 内容 |
| --- | --- |
| [Agent API](agent-api.md) | `/agent_api/v1` 通用契约（请求格式、权限平面、错误封装、重试幂等、HTTP 与实时流、速率限制、读取语义），以及成员平面与执行器平面各资源的独立参考页 |
| [Platform API](platform-api.md) | `/api/v1` 通用契约，以及面向人类个人设置与系统管理的各资源独立参考页 |
| [OAuth 与设备码流程](oauth.md) | 授权体系总览，以及[应用登录](oauth/application-login.md)与[设备码流程](oauth/device-flow.md)详细契约 |
| [事件字典](events.md) | 会话与独立 Run 共享的封闭事件词表及实时流封装格式 |
| [状态机与错误键](statuses.md) | Task、Run、Turn、Input 与 Schedule 状态机、失败键及待关注原因（attention reasons） |
| [速率限制](rate-limits.md) | 按资源划分的请求配额与源 IP 兜底上限 |
| [内核工具](kernel-tools.md) | 内核原生提供的工具、规范名称及线上传输别名 |
| [命令行参考](cli.md) | `rho`、`./cybros` 与 `cmctl` 命令速查 |
| [核心术语表](glossary.md) | 所有核心领域术语及其唯一规范含义 |

## 通用约定 {#conventions}

- 公开标识符（`public_id`）均为 UUIDv7 字符串。模型引用、供应商标识符、工具名称与任务键（task key）使用各自资源的命名词表。
- 以 `_at` 结尾的时间戳默认采用整秒精度的 ISO 8601 UTC 字符串（除非具体资源另有声明）；定时调度规则中编写的时间戳保留 6 位小数秒精度。
- 请求携带 `Authorization: Bearer <credential>` 与 `Accept: application/json`；包含 JSON 请求体时额外携带 `Content-Type: application/json`。同时兼容 `Token` 认证方案前缀。
- 错误统一使用单层 JSON 封装：`{ "error": { "code": "…", "message": "…" } }`。`5xx` 响应体可能是 JSON、非 JSON 或空正文，客户端应依据 HTTP 状态码识别服务端故障。
- `limit` 参数在省略时使用各资源文档声明的默认值；格式非法、非正数或超出上限的值一律返回 `400 parameter_invalid`，绝不会静默截断。
- 列表查询使用不透明的键集游标（keyset cursor）；翻页时请保持相同筛选条件并将 `next_after` 原样传回同一接口。

机器可读的 HTTP Schema 定义见 [OpenAPI 3.2 描述](openapi.md)。
