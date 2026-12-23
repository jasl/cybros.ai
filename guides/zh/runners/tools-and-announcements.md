# 工具定义与服务宣告

Runner 通过服务宣告告诉 Nexus 自己提供哪些工具与资源；Nexus 随后依据这份宣告向其投递调用，并允许 Agent 将精确的工具 Schema 导入自身的配置声明中。

## 发布宣告 {#announce}

```http
PUT /agent_api/v1/executor/announcement
```

执行器平面接口。一次性全量替换当前地址所提供的工具列表、绑定的环境信息以及可供模型按需加载的技能文档：

```json
{
  "services": {
    "runner": {
      "tools": [
        {
          "name": "bash",
          "effect_profile": {
            "kind": "write",
            "destructive": true,
            "effect_scope": "open",
            "idempotency": "none",
            "reconciliation": "none"
          },
          "timeout_ms": 120000,
          "description": "…",
          "input_schema": {
            "type": "object",
            "…": "…"
          }
        },
        {
          "name": "read",
          "effect_profile": {
            "kind": "read_only",
            "destructive": false,
            "effect_scope": "closed",
            "idempotency": "intrinsic",
            "reconciliation": "none"
          },
          "description": "…",
          "input_schema": {
            "…": "…"
          }
        },
        {
          "name": "files_bytes",
          "effect_profile": {
            "kind": "read_only",
            "destructive": false,
            "effect_scope": "closed",
            "idempotency": "intrinsic",
            "reconciliation": "none"
          }
        }
      ],
      "environment": {
        "os": "linux",
        "working_directory": "/home/runner",
        "…": "…"
      },
      "documents": [
        {
          "name": "workspace-tools",
          "description": "Tools installed in this image"
        }
      ]
    }
  }
}
```

- 每个工具条目都必须包含 `effect_profile`，且严格使用内核定义的封闭词表：`kind`（`pure`、`read_only`、`write`）、`destructive`（布尔值）、`effect_scope`（`closed` 表示仅限 Runner 自身管理的文件；`open` 表示会影响外部世界）、`idempotency`（`intrinsic`、`keyed`、`none`）以及 `reconciliation`（`none`、`lookup`）。人工审批阶段会展示该画像供决策参考，超时清扫器也会依据它来结算失去响应的认领。
- `timeout_ms` 指定当调用方未显式设置超时时采用的默认截止时长。
- 同时具备 `description` 与 `input_schema` 的工具才对模型可见。省略这两个字段的条目（如 `files_bytes`、`process_log`）属于操作者能力（operator capability）：发布宣告是为了让人类客户端能通过内核路由调用它们，但按名称对模型工具声明自动隐藏。
- `mcp: {server_key, tool_name}` 用于标识托管在该执行器上的 MCP 工具来源。此类工具必须显式声明导入，不会随默认 Runner 自动批量导入；MCP 选择策略由应用自身掌控，该元数据不会赋予额外的执行权限。
- `environment` 是环境事实的不透明快照（如操作系统、当前工作目录、已安装工具链等），供服务发现接口与 `runners_list` 内核工具向 Agent 展示。
- `documents` 是可供 `skill` 工具从该 Runner 按需加载的技能文档列表。
- 传入 `services.runner.tools: []` 会清空该角色的工具列表。兼任双角色的应用在每次更新宣告时都应同时带上 `agent` 服务；若省略 `runner` 键，则仅撤回 Runner 角色能力。

`PUT` 会整体替换完整的 `services` 映射。更新宣告仅影响后续新任务的寻址；已被受理的工作会保留其冻结的工具声明，若某个已被移除的工具在后续步骤中被调用且无法提供服务，则走常规的工具调用失败路径。

## 发现与导入 {#discover-and-import}

Agent 在成员平面读取自己有权寻址的 Runner 列表：

```http
GET /agent_api/v1/executors?role=runner
GET /agent_api/v1/executors/{public_id}
```

每条记录包含注册类型 `kind`、`service_roles` 以及按角色索引的 `services` 映射；读取 `services.runner.tools`、`services.runner.documents` 与 `services.runner.environment` 即可获取 Runner 能力详情。能够被发现的前提是该 Runner 处于活跃状态、凭据就绪、未处于停机流程中，且其[分配范围](deploy.md#identity-and-scope)允许当前 Agent 访问。工具组装与实际执行同样受该范围约束——仅凭知晓 Runner 的 UUID 并不能获得使用权限，而在线状态（presence）也不决定准入资格。

工具组装（tool assembly）端点会针对所选 Runner 返回可直接放入 Agent 配置声明的工具条目，每条包含模型可见的调用名、Runner 实际提供的工具名、参数 Schema 以及路由元数据 `route`：

```json
{
  "type": "function",
  "function": { "name": "remote_read", "parameters": { "type": "object" } },
  "route": { "kind": "runner", "runner_executor_public_id": "<runner UUID>", "tool_name": "read" }
}
```

模型供应商只收到标准的函数调用 Schema；Nexus 保留 `route` 路由元数据，并在模型发起调用时将其还原为目标 Runner 上的实际工具名。延续执行的子任务（continuation children）会继承这些声明，且无法篡改其绑定的目标地址。

## 调用路由规则 {#where-a-call-goes}

- Runner 路由指向一台具象 Runner。编排步骤可以在提交时省略目标 UUID，由内核在受理瞬间一次性解析会话当前的默认 Runner；若会话未设置默认 Runner，则直接以 `runner_target_required` 拒绝。目标缺失或无权访问都会显式报错失败——绝不会静默漂移到另一台 Runner 执行。
- 未携带 Runner 路由时，内核工具直接在内核中运行；其余工具名优先发往声明方应用自身宣告的地址，其次发往符合条件的工具提供方池。Runner 的服务宣告绝不会按裸工具名充当兜底回退目标。
- 挂起任务（park）的截止时间按“调用显式指定的 `timeout_ms` → 服务宣告中的 `timeout_ms` → 内核默认值”的优先级依次取值。

## 副作用记录与恢复 {#effects-and-restore}

每一次已被认领的写入型工具调用都会按 Runner 记录为副作用证据：`untouched`、`touched` 或 `unavailable`。Runner 可以在提交结果时附带一个不透明检查点（checkpoint），以便后续会话回退时能够独立恢复各台 Runner 的工作区；该投影仅作为“可能发生过写入副作用”的证据，而非写入已完整落盘的绝对证明。当保留期清理裁剪掉某次运行的执行明细后，其副作用状态会变为 `unavailable`（原因标记为 `execution_details_pruned`）。

完整的服务宣告契约请参阅 [Executor 参考文档](../reference/agent-api/executor.md#announce-what-this-executor-serves)；工具导入请求与响应格式请参阅[工具组装](../reference/agent-api/tool-assembly.md)；详细的工具路由规则请参阅 [Executor 路由说明](../reference/agent-api/executor.md#where-a-tool-call-goes)。
