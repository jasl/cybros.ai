# 产物捕获与按需读文件

Runner 将工具产出的文件作为**捕获产物（captures）**发布，同时也允许用户按需从其运行环境中读取任意文件字节。这两类数据流与其他所有通信共享同一套纯出站拓扑：Runner 主动上传，Nexus 持久化存储，客户端统一从 Nexus 读取。

## 发布捕获产物 {#publish-a-capture}

```http
POST /agent_api/v1/executor/uploads
```

执行器平面接口。Runner 先上传二进制字节并获取上传资源的 `public_id`，随后在提交结果时以 `resource_link` 形式引用该 ID：

```json
{
  "claim_token": "…",
  "content": [
    { "type": "text", "text": "Rendered the chart to chart.png." },
    { "type": "resource_link", "uri": "nexus://uploads/<public_id>", "name": "chart.png", "mimeType": "image/png" }
  ]
}
```

结果提交动作会正式绑定该捕获产物。链接只能指向当前执行器自己上传的捕获产物，或当前任务已封存的子操作观测结果所保留的产物；引用其他任何上传资源都会被拒绝（返回 `422 unknown_result_upload`），且原挂起任务保持未结算状态。当当前模型支持相应媒体类型时，绑定的图片或 PDF 会作为附件直接传递给模型；其余类型的资源链接由客户端界面负责展示，而工具返回的文本说明中也已注明文件路径。

## 读取文件字节 {#read-bytes}

```http
GET /agent_api/v1/uploads/{public_id}/bytes
GET /agent_api/v1/uploads/{public_id}/thumbnail
GET /agent_api/v1/uploads/{public_id}/preview
```

成员平面接口。上传创建者本人可直接读取；任何对引用该上传的可读记录（例如某条会话输入的附件，或某条工具结果的捕获产物）具备访问权限的成员同样可以读取。支持通过 HTTP `Range` 请求分片读取，并支持强 `ETag` 与 `If-None-Match` 条件请求（未变更返回 `304`）。缩略图（256 px）与预览图（1600 px）由 Nexus 按需生成，速率限制为每分钟 30 次。

## 按需读取 Runner 上的文件 {#files-on-the-runner-on-demand}

对于任何工具结果中未曾显式引用的文件（如运行日志、编译产物），人类客户端可以通过 Runner 的 `files_bytes` 能力按需拉取，也可以通过 `process_log` 读取后台进程输出。这两项能力在服务宣告中均省略了 `description` 与 `input_schema`，因此模型永远不会看到它们。每次拉取本质上是一次定向操作者调用：创建一个包含显式路由工具步骤的单任务独立 Run，完全走标准的认领、续期、提交与故障恢复链路。文件字节始终以捕获产物形式返回，并支持 `Range` 分段读取。

rho 守护进程访问自身的 Local 环境时会直接读取本地文件，访问远程 Runner 时则经由 Nexus 中转。在 CLI 中可通过 `rho ps`（或 `rho processes`）、`rho logs` 与 `rho kill` 管理后台进程；浏览器端则统一通过 rho 下载或在线预览产物（包括位于独立远程 Runner 上的产物）。

## 读取任务输入附件 {#attachments-to-a-task}

当某次工具调用的输入引用了上传文件（例如 Agent 要把一份文档导入 Runner 处理）时，执行器可携带 `Claim-Token` 请求头，通过任务专属附件端点读取其元数据与字节内容：

```http
GET /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/attachments/{upload_public_id}
GET /agent_api/v1/executor/inbox/{run_public_id}/{task_key}/attachments/{upload_public_id}/bytes
```

## 保留期规则 {#retention}

被结果引用的捕获产物与该结果共存亡。当账户的执行明细保留窗口到期并裁剪掉某次 Run 的执行明细时，归属该次调用产出的捕获文件会随之一起清理；而会话输入附带的附件则随会话输入一直保留。详见[保留策略、用量与预算](../operate/retention-usage-budgets.md)。

上传资源的完整字段表请参阅 [Uploads 参考文档](../reference/agent-api/uploads.md)；执行器上传端点与结果绑定规则请参阅 [Executor 参考文档](../reference/agent-api/executor.md#publish-a-capture)。

## Git 变更审阅 {#git-review}

`rho-env` 还会宣告一项名为 `git_review` 的操作者能力，同样对模型工具声明隐藏。它走标准的定向工具任务链路，副作用画像为只读（`read_only`）。输入参数接受可选的 `root`、`base`（完整提交哈希）与 `path`；省略时默认使用 Runner 当前工作目录与 `HEAD`。响应包含仓库根目录与解析后的提交哈希、变更文件路径与状态列表，并可按需附带单个文件的统一格式补丁（unified patch）、状态及内容指纹。列表包含未跟踪文件（untracked files），但关闭了重命名检测，因此文件移动会体现为一删一增。

单次读取设有 10 秒超时上限；文件名列表输出与单个文件补丁各自上限为 32 KiB，最多列出 200 个文件。文件状态取值为 `text`、`binary`、`too_large` 与 `unavailable`，超限截断的列表会显式打标。非 Git 目录或找不到目标提交会返回错误。该能力绝不写入文件、创建检查点或回滚历史。

WebUI 中的[单轮回复代码改动卡片](../use/files-images-memory.md#review-working-directory-changes)读取的是持久化下来的执行结果，而非实时调用 `git_review`。启用检查点功能后，`rho-env` 会在每次写入型工具返回的 `metadata["rho.changes"]` 中附带一份有界累积变更文档，记录绑定的根目录、基线清单哈希、捕获时间，以及各变更文件的状态、文本补丁与增删行数（可用时）。若后续出现一份空的变更文档，说明该次 Run 已将此前的改动全部还原。该变更文档对模型不可见，生命周期跟随所属执行结果的保留期；清理本地检查点快照不会删掉已记录在结果中的补丁文本，内核对 `metadata` 的通用处理语义也保持不变。
