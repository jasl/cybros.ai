# 直接模型调用

**InferenceRequest** 是脱离任何会话上下文的单次有界、密封模型调用：没有对话历史、没有工具循环、也没有轮次（Turn）。它适用于文本分类、结构化信息抽取、向量嵌入（embedding）、语音合成与转写、图像生成与编辑，或任何由你的应用自行掌控完整请求内容的模型调用场景。

```http
POST   /agent_api/v1/workspaces/{workspace_id}/inference_requests
GET    /agent_api/v1/workspaces/{workspace_id}/inference_requests
GET    /agent_api/v1/workspaces/{workspace_id}/inference_requests/{id}
DELETE /agent_api/v1/workspaces/{workspace_id}/inference_requests/{id}
POST   /agent_api/v1/workspaces/{workspace_id}/inference_requests/{id}/cancellation
GET    /agent_api/v1/workspaces/{workspace_id}/inference_requests/{id}/events
GET    /agent_api/v1/workspaces/{workspace_id}/inference_requests/{id}/files/{index}
POST   /agent_api/v1/workspaces/{workspace_id}/inference_requests/input_estimate
WS     /agent_api/v1/cable
```

## 工作负载类型 {#workloads}

使用 `GET /agent_api/v1/models?workload=…` 按工作负载发现当前可用的模型：

| 工作负载（Workload） | 用途 |
| --- | --- |
| `text_generation` | 文本生成回复，支持可选推理控制，并在模型支持时原生接收图片或 PDF 输入 |
| `image_generation` | 生成或编辑图片 |
| `speech_generation` | 文本转语音（TTS） |
| `transcription` | 语音转文本（ASR） |
| `embedding` | 生成文本向量嵌入 |
| `decision` | 在受支持的路由上执行快速结构化决策 |

每个模型定义都声明了自身的能力集、窗口上限与可选定价；按工作负载查询时，仅返回所属供应商已启用、凭据就绪且设为可见的模型。

## 请求生命周期 {#lifecycle}

1. 携带模型引用、对应工作负载的请求体以及 `Idempotency-Key` 创建请求。请求在提交瞬间即被密封冻结，后续修改模型配置绝不会改写已提交的请求；重复提交相同幂等键会按文档契约重放创建回执。
2. 通过 HTTP 轮询、该请求的 `events` 流，或 `/agent_api/v1/cable` 上的 `AgentAPI::V1::InferenceRequestEventsChannel`（支持 `items: "events"`，或用 `items: "lifecycle"` 仅订阅 `run_status` 与 `result`）跟踪执行状态。事件重放遵循与会话完全相同的游标与水位线（watermark）契约。
3. 读取最终结果（生成的二进制文件通过 `…/files/{index}` 流式读取）以及记录的实际用量。若遇到安全分类器拒答（classifier refusal），或可重试的传输/服务端故障耗尽单路由重试次数，系统可在请求声明的模型/供应商约束与有限尝试预算内，自动按已捕获的有序回退列表尝试下一候选模型。最终请求记录会如实报告实际完成作答的模型；详见[模型选择与故障恢复](../reference/agent-api/models.md#model-selection-and-recovery)。
4. 不再需要结果时可通过 `…/cancellation` 取消运行中的请求，或对已进入终态的请求调用 `DELETE` 将其置为墓碑状态删除。

`input_estimate` 是一个无写入副作用的预估接口，可在真正发起付费调用前预先校验请求输入是否超出目标模型的上限。

## 网关统一行为 {#gateway-behavior}

直接模型调用与会话回复共享完全一致的模型目录、凭据托管、推理控制、提示词格式适配及计费规则：请求根据目标模型的定义编译，思考模式通过 `reasoning_enabled` 与 `reasoning_effort` 控制，且已知价格的模型调用会按账户计费单位自动记入用量账本。速率限制按资源统计（默认每分钟 6,000 次请求，由创建、列表与读取操作共享）。

## 何时应改用会话或独立 Run {#when-to-use-a-conversation-instead}

如果某次调用需要记住前序多轮往返、调用工具、向人类用户提问确认、转入后台异步执行或稍后回传报告，它就应当放在会话轮次或独立 Run 中执行；详见 [DAG 与代码编排](orchestration.md)。

各类工作负载的完整请求/响应结构、幂等重放契约与状态码详见 [InferenceRequests 参考文档](../reference/agent-api/inference-requests.md)；模型发现与推理档位选择详见[模型与供应商发现](../reference/agent-api/models.md)。
