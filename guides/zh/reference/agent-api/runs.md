# 运行（Runs）——任务粒度的编排面

Run 的执行引擎是一张动态生长的有向无环图（DAG）。**写入面以任务为粒度，并按编写顺序依次放置**：客户端只负责编写**步骤（steps）**——`tool`、`model`、`ask`、`wait`，以及用于并行扇出的 `parallel`——内核之外的任何调用方都不直接编写依赖边或同步屏障：内核根据步骤书写顺序以及显式声明对前置叶节点或竞速组的 `after` / `results` 引用，自动布设所有依赖边与屏障。原始构图字段（`tasks`、`depends_on`、`input_from`、`kind`、`mode`、`quorum_k`、`loser_policy`、`serial`、`join`、`reading`、`detach`、`deliverable`、`window`）一旦传入会**按字段名明确拒绝**并返回 `edge_authoring_refused`；直接提交原始 `nodes` / `edges` 构图同样以 `graph_authoring_not_available` 拒绝——这正是保证任务图结构严密自洽的根本设计。

**整张任务图完全可读**：每个任务读回其 `key`、`kind`、`status`、`after`（当前前置依赖键列表，当模型任务展开后续工作时可动态更新），以及尚未启动时的 `waiting_on`（当前仍在等待的上游任务键列表）；整次 Run 的全貌——每一个节点、每一条依赖边以及一段 Mermaid 流程图——通过 `/graph` 路由返回，供调试、E2E 验收取证与前端工作流可视化使用；整体推进阶段则通过 `/phases` 路由读取。任务图与演进记录还暴露布尔值 `mainline`，用于标识主线模型轮次。这些均为只读投影而非编写字段；内部数据库行 ID、延续来源指针、依赖倒计数与代数版本号始终保持私有。

**独立 Run（standalone run）本身就是一个完整宿主（host）**：它在自己的地址下完整承载与会话同构的交互契约——统一的输入等候室（`…/inputs`，即 Run 输入入口）与统一的事件平面（`…/events`，即 Run 事件流）——并在自身记录旁一并渲染出轮次形态（`turn`，详见下文），使面向对话形态编写的客户端可用同一套词表消费两类资源。单独创建的 Run 自带原本由会话声明的外壳配置（`prompt_mechanism`、`approval_mode`、`approval_rules`）。而会话托管的 Run（由会话的某个 Turn 物化生成的 Run）不设独立的输入入口与事件流：两者均归属其所属会话，直接访问该 Run 的对应子地址会返回 `409 conversation_hosted` 并指明所属会话。

## 路由总览 {#route-list}

```
GET  /agent_api/v1/tools
GET /agent_api/v1/runs
GET /agent_api/v1/run_candidates
GET  /agent_api/v1/workspaces/{workspace_public_id}/runs
POST /agent_api/v1/workspaces/{workspace_public_id}/runs
GET  /agent_api/v1/workspaces/{workspace_public_id}/runs/{public_id}
POST /agent_api/v1/workspaces/{workspace_public_id}/runs/{public_id}/start
POST /agent_api/v1/workspaces/{workspace_public_id}/runs/{public_id}/pause
POST /agent_api/v1/workspaces/{workspace_public_id}/runs/{public_id}/resume
POST /agent_api/v1/workspaces/{workspace_public_id}/runs/{public_id}/stop
GET  /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/phases
POST /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/tasks
DELETE /agent_api/v1/workspaces/{workspace_public_id}/runs/{public_id}
GET  /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/tasks/{task_key}
GET  /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/tasks/{task_key}/request
POST /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/tasks/{task_key}/resolution
GET  /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/transcript
GET  /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/graph
POST /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/tasks/{task_key}/retry
GET  /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/inputs
POST /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/inputs
PATCH /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/inputs/{public_id}
DELETE /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/inputs/{public_id}
POST /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/inputs/reorder
POST /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/tasks/{task_key}/abandon
POST /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/tasks/{task_key}/approve
POST /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/tasks/{task_key}/deny
POST /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/tasks/{task_key}/cancel
POST /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/tasks/{task_key}/compact
PUT  /agent_api/v1/workspaces/{workspace_public_id}/runs/{run_public_id}/default_runner
```

## 路由详解 {#routes}

### 创建 Run {#create-a-run}

```http
POST /agent_api/v1/workspaces/{workspace_id}/runs
```

使用 `{run: {steps: […], billing_subject?, prompt_mechanism?, approval_mode, approval_rules?, default_runner_executor_public_id?, speaker_public_id?, model_selection?, fallback_models?}}` 创建一个 Run。

可空的默认 Runner 字段用于在客户端编写的 Runner 工具步骤省略目标时提供默认落点；若显式指定了默认 Runner，它必须是对创建者当前存活且合资格的 Runner。模型工具声明自带其具体目标，同一个 Run 内可包含分布在不同 Runner 上的多个任务。准入阶段会独立于后续派发与认领冻结每个任务的目标。完整 Run 文档对外暴露可空的 `default_runner` 与 `runner_effects`。

`speaker_public_id` 可选指定由创建方 Agent 管控的渠道发言人（ingress Speaker），规则与[会话输入入口](conversation-inputs.md)一致。省略或传 `null` 时选用创建者自身的成员发言人身份。选定的发言人主体会冻结进该 Run 的记忆绑定中；而创建该 Run 的 User 依然是执行主体（execution principal）。传入未知 Speaker、其他 Agent 名下的渠道 Speaker 或显式点名成员 Speaker 均返回 `403 not_authorized`。该选择器纳入创建回执摘要计算：在同一个 `Idempotency-Key` 下改动它会返回 `409 idempotency_envelope_mismatch`。

`model_selection` 捕获初始模型选择意图与替换约束；`fallback_models` 捕获有序备选模型列表。省略时沿用创建方 Agent 当前生效的常驻候选列表，传 `[]` 则禁用回退。客户端编写的模型步骤可针对自身获准入的工作单独覆盖这些值，详见[模型选择与恢复](models.md#model-selection-and-recovery)。独立 Run 创建入口不接受内联 `agent_configuration`。

### 设置默认 Runner {#set-the-default-runner}

```http
PUT /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/default_runner
```

使用 `{default_runner: {executor_public_id: UUID | null}}` 替换独立 Run 的默认 Runner。成功返回最新 Run 文档，并在值发生变更时发出 `default_runner_changed` 事件。Runner 不存在返回 `404 runner_not_found`；Runner 不合资格返回 `409 runner_not_eligible`；调用方无写入权限返回 `403 not_authorized`。重复设置相同值直接成功且不重复发送事件。已获准入的任务、待批项、截止时间、重试与已有认领均保留原有目标不变。会话托管的 Run 调用此接口返回 `409 conversation_hosted`，其默认 Runner 偏好归所属会话管理。

### Run 的最终回答归属 {#what-the-run-answers-with}

调用方无需也不能手工指定最终交付目标（deliverable）：按结构设计，请求信封的最末端（最后放置的步骤，或并行扇出的汇聚后继步骤）自动成为该 Run 的最终回答，并由引擎随轮次推进自动前移；创建或追加回执中的 `deliverable_task_key` 会明确告知当前指向哪一个键。在外壳（shell）顶层传入 `tasks`、`deliverable`、`tools` 或 `compaction_policy` 会以 `422 edge_authoring_refused` 拒绝并在 `path` 中指明违规字段——步骤所需的 `tools` 与 `compaction` 应写在种子 `model` 步骤上。`billing_subject` 在创建时完成核验（在所属账户下自动创建或核实归属调用方所有——使用他人名下的计费主体键会以 `billing_subject_not_owned` 拒绝），冻结后的计费主体对将随每个步骤的用量回执一并记录。

### 外壳配置（Shell） {#the-shell}

独立 Run 在创建时冻结与会话轮次同等的配置上下文。可选的 `memory_context` 使用[相同的记忆来源语法](conversation-memory.md#named-bindings)绑定相对作用域或精确集合 UUID（仅不含 `conversation` 来源）；集合身份在创建时捕获固定，后续读取不会重新挑选默认集合。

`prompt_mechanism` 取以下三个枚举值之一：

- `raw`（未指定时的默认值）：种子任务自身的 `prompt`、`instructions` 与 `tools` 直接构成完整请求。
- `default` 与 `assembly`：种子请求在创建时由统一组装器一次性编译封存——依次拼入创建者档案的 `system_prompt`、工作区的 `character`、创建者所属人类监护人的 `persona` 以及实际生效的记忆根集合（不含会话记忆行或对话历史），最后接上提示词正文。Agent 的记忆根包含其自身的 `agent/` 笔记、`workspace/` 以及针对已捕获 `speaker/` 的笔记，不包含其人类监护人的 `user/` 个人记忆。创建者的 `memory_context_limit` 会收窄这些记忆根；提示词模板则独立筛选提示词槽位（包括 `persona`）。创建阶段不解析具体模型（因此不做模型窗口大小裁剪；精确窗口准入留待调度器执行），编译产物直接封存替代首步骤的原始正文，后续每一轮均原样重放这份封存前缀。已拼入种子请求的记忆文本保持固定不变；后续运行中的记忆工具调用则从已捕获的集合身份读取实时最新内容。在外壳声明下，`assembly` 读取创建者已存储的 `prompt_template`（无论其常驻模式为何；若创建者没有保存模板——例如人类成员或未存储模板的 Agent——则返回 `422 prompt_template_missing`），而 `default` 则始终使用内置标准顺序（无论创建者声明为何）。在这两种模式下，第一个步骤必须是 `model` 步骤（否则在 `steps[0]` 处报 `invalid_steps` / `seed_not_a_model_step`），且拒绝在该步骤上传入 `instructions`（在 `steps[0].instructions` 处报 `instructions_raw_only`，因为系统提示通道已统一走封存消息列表）。步骤编写的原始 `prompt` 仍保留为单任务读取的 `prompt` 字段与摘要器读取的 `User:` 行——任何槽位文本与记忆内容都不会混入压缩摘要。传入这三个值之外的字符串返回 `422 invalid_prompt_mechanism`。

#### 原始模式单工具 Run {#a-raw-single-tool-run}

在默认的 `raw` 模式下，种子步骤可以仅仅是单个 `tool` 步骤：该步骤的结果即为整次 Run 的最终回答，待任务进入终态后通过 `GET …/tasks/{key}` 读取；全程不跑模型轮次、不调大模型，也不投递回执邮件。成员正是通过这种方式请求某项只有特定 Runner 才能完成的操作（见 `executor.md` 的请求章节）：以 `{steps: [{tool: {name, input, route: {kind: "runner", runner_executor_public_id: UUID}, timeout_ms?}}], approval_mode, prompt_mechanism: raw}` 创建 Run，再调用 `start` 启动。该工具行凭其来源（`author`）默认直接放行，除非某条显式点名 `origin: author` 的审批规则拒绝它或要求 `ask`（未指定 `origin` 的规则仅作用于模型生成的调用）。若该唯一工具交付目标未能成功完成，Run 同样会按通用规则挂起在 `needs_attention`（原因 `deliverable_unresolved`）。

### 审批模式与规则 {#approval-mode-and-rules}

`approval_mode` 为必填项——取 `bypass | ask | rules` 之一——不设隐式默认值：传 `null` 或词表外的值返回 `422 invalid_approval_mode`。`approval_rules` 为可选规则列表（见下文审批章节），与审批模式一并冻结在 Run 行上；格式错误的规则列表返回 `422 invalid_approval_rules`。外壳的这三个核心配置均计入创建幂等摘要：同一个 `Idempotency-Key` 下传入不同的外壳配置返回 `409` 不匹配错误。`tools` 与 `compaction` 仍像常规一样声明在种子步骤上。支撑会话轮次的 Run 则携带该 Turn 自身的 `prompt_mechanism`（当输入指定 `context_mode: raw` 或使用 `raw` 档案时为 `raw`），供上下文压缩分支读取判断。

### 编译期失败 {#compile-failures}

Run 要么带着合法任务图完整诞生，要么完全不创建；编译校验失败会按精确字段路径返回：`{ error: { code: invalid_steps, steps: [{code, path}] } }`，其中 `path` 对应请求 JSON 树中的精确位置（如 `steps[0].model.depends_on`）。工具步骤的 `input` 与底层任务行一样受规范化 JSON 64 KiB 上限约束：超限时在该步骤的 `input` 路径上报 `tool_input_too_large`，而整个请求信封超出 1 MB 上限时则返回 `steps_payload_too_large`。

### 幂等性 {#idempotency}

创建 Run 接受可选的 `Idempotency-Key` 请求头，长度上限为 255 字节；超长返回 `400 parameter_invalid`。使用相同幂等键重复发送相同请求会返回 `200`、当前存活的 Run、`replayed: true` 以及最初的种子 `receipt`（包含其中的 `resolution_tokens`）；后续追加步骤绝不会覆盖这份初始创建回执。由于网络超时重试的客户端无从得知上一次丢失响应所生成的 Run ID，系统按工作区范围索引该回执以找回原 Run；同一幂等键下传入不同请求信封则返回 `409`。该幂等键在同一工作区内按调用方隔离，并自 Run 创建起保留 24 小时；过期后再次使用同一键将视作全新创建，原 Run 不受任何影响。

### 追加工作 {#append-work}

```http
POST /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/tasks
```

**唯一的任务追加入口**：请求体为 `{ steps: […], expected_revision?: n }`，配合必填的 `Idempotency-Key` 请求头，以及可选的 `resolve: [...]`——在追加步骤**之后**同一事务内原子执行的等待任务解决列表，使同一次信封中新放置的步骤可以直接依赖并读取刚刚在同批次被解决的 `ask`。

每次编写的追加信封默认接续当前 Run 的交付目标末端：其首个步骤自动等待原交付目标；顶层 `model` 步骤延续主线尾部并读取 `results` 点名的结果；`after` 与 `results` 可按 key 引用当前 Run 中更早的任意任务行（无论是本次信封内排在前面的步骤，还是更早追加批次中的步骤），而本次信封的最末端将成为新的交付目标。引用早期任务行时，等待和读取的都是当前代表该行最终产出的节点：使用过工具的 `model` 步骤对应其最后一轮回答，拥有子操作的父工具对应其最终发布结果——绝不会错读初稿或内部子步骤的中间结果。例如先提交 `diff → parallel(review, check) → checkpoint`，随后单独追加一个点名 `results: [diff, review, check, checkpoint]` 的汇总步骤，该汇总步骤照样能完整拿到这四份结果。跨追加批次之间不存在任何隐式按位置传递：在挂起状态下追加修复步骤时，同样通过显式点名失败任务 key 来衔接。追加后台分离（`detached`）步骤不会移动交付目标指针。

在创建任何任务行之前，入口层设有两项不带路径位置的 `409` 守卫：

- `tip_live`：当主线轮次仍在运行时，试图追加延续主线轮次的步骤（即顶层 `model` 步骤）会被拒绝（不延续主线的信封——如纯 `ask` / `tool` 步骤、由全新分支组成的 `parallel` 或 `detached` 步骤——则允许直接挂载在该活跃轮次下方）。
- `tip_unresolved`：当前交付目标已失败或被跳过且尚未经人工裁决（请先执行重试、放弃，或在挂起态追加修复步骤）。

另外两项 `409` 校验当前信封与 Run 整体状态的一致性：`duplicate_task_key`（步骤 key 与该 Run 已有任务重名，或同一信封内重复出现两次）与 `run_not_appendable`（Run 当前不处于 `pending`、`running`、`paused` 或 `needs_attention`，或已被软删除）。

追加回执格式为 `{accepted_task_keys, steps, deliverable_task_key, revision, resolution_tokens}`：其中 `steps` 按任务 key 镜像还原请求树结构（竞速组呈现为 `{parallel: [...], key}`，带内核为其屏障生成的 key），每一次客户端追加都会留下回执记录——这正是 `/phases` 路由渲染阶段视图的数据来源（无显式幂等键的内部操作使用外部无人持有的生成键）。`resolve` 数组元素可为单个任务 key 字符串或 `{task, content?}`，且**仅限成功完成（completed）结果**（绝不允许编写信封静默地把失败结果反转成成功——若需提交失败结果，请调用专门的 `/resolution` 接口，否则此处返回 `422 unsupported_resolve_outcome`）。`resolve` 中只要有任何非法条目，整个请求事务全部回滚：既不追加任何新步骤，也不解决任何等待任务（返回 `unknown_await` 或 `await_not_resolvable`）。

并发围栏：`expected_revision` 不匹配时返回 `409 stale_revision` 并附带 `current_revision`；重放相同幂等键原样返回**最初那份回执**（`replayed: true`，含最初签发的 `resolution_tokens`）；相同幂等键搭配不同信封内容返回 `409 idempotency_envelope_mismatch`。追加幂等键在同一 Run 内全局共享（不按调用方切分），保留期 24 小时；过期后恢复常规追加校验，回执过期绝不会删除已建任务或回退 Run 的 `revision`。`revision` 计数器是追加入口专属的并发协调事实：编写者基于上一次回执拿到的 `revision` 施加乐观锁，执行轨迹（trace）中故意不暴露该字段——只读过轨迹的写入者可在不传 `expected_revision` 的情况下仅凭幂等键发起追加。

### 读取执行轨迹 {#read-the-trace}

```http
GET /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}
```

返回完整执行轨迹（trace）：Run 状态、`deliverable_task_key`、`tasks[]`、`task_progress` 计数汇总、生命周期时间戳（`started_at` / `paused_at` / `completed_at`），以及任何当前生效的关注项 `attention: {reason, blocked_task_keys, blocked_task_overflow?}`——只要关注原因仍在生效就会渲染（包括处于 `running` 状态的模型提问，并非仅限 `needs_attention` 挂起态）。`blocked_task_keys` 采用与 `attention_required` 事件完全相同的筛选规则与数量上限（包括竞速结算后的图收敛规则），使客户端在切回查看早期候选回答时无需自行从任务状态反推整张图规则即可找回当前待答提问或待批工具。列表页使用的紧凑投影则仅保留 `attention: {reason}`。

完整轨迹还包含冻结在该 Run 上的 `approval_mode`（应用从工具调用派生延迟工作时，可将其与调用轮次的模型及工具声明一并继承保留），以及可空的 `requester_speaker_public_id`：记录最初发起方的 Speaker UUID，沿派生执行已获准入的来源及保留的回调回执传递；独立 Run 或无法确定初始请求方时为 `null`；合并消费多个回调的回复则记录各回执共同指向的请求方 Speaker。该字段在执行明细过期清理后依然保留，但在紧凑 Run 列表中省略。轨迹顶层同样不设截止时间字段：失败挂起没有倒计时，而提问的截止时间（单次最长 24 小时的 `deadline_at`）存储在其各自的任务行上，到期后转入等待人工裁决。

`turn: {status, failure_reason_key?, public_id?, conversation_public_id?, answering_user_public_id?, model?}` 是并列附在 Run 行旁侧的**轮次形态（turn shape）**（紧凑 `basic` 投影中也包含）：

- 对于独立 Run，`status` 是对其自身行状态的确定性代数映射——`pending`（刚创建）、`running`（运行中、已暂停、取消排空中，或在时钟内等待回答问题）、`failed`（带原因处于 `needs_attention`，或带失败原因取消）、`completed` / `canceled`，并在重试或提交回答后重新回到 `running`——且不含会话/轮次 ID 字段；
- 对于会话托管的 Run，它直接反映所属 Turn 行的状态，携带 Turn 与 Conversation 的公开 ID、冻结的 `answering_user_public_id`（可能与会话当前的默认回答方不同）、仅当该 Turn 当前激活候选仍归属本 Run 时才出现的 `failure_reason_key`（人工编辑可能已覆盖候选），以及 `model`——形如 `{model: "provider/model", reasoning_enabled?, reasoning_effort?}`（与任务自身的模型结构一致）——这是外部跟随者读取会话轮次实际运行模型的**权威位置**：当回答方声明了自身的 `default_model` 时取该默认值，否则取发起输入行携带的模型，确保仅挂载监听被派生子会话的程序绝不会因不知晓模型而发生传输错误（rho 的 `say` 在自身无默认模型时即读取此处）。独立 Run 的顶层 `turn` 不含 `model`，因为其内部每个任务各自携带模型定义。

Run 自身的 `status`、`failure_reason` 与 `attention` 保持原样不变——`turn` 形态只是**并列新增**在旁侧，绝不覆盖替换原有字段。独立 Run 的完整投影还携带 `input_queue: {limit, held}` 以展示其输入等候室的当前占用数（队列明细见 `GET …/inputs`）；会话托管 Run 的输入队列则归属其所属会话。

### 读取演进记录 {#read-the-transcript}

```http
GET /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/transcript?before=&limit=&prefix=
```

**对话主线程视图**：展示人类用户看到的对话过程，区别于底层任务图的编排全貌。上文的执行轨迹（trace）是编排视角，而此处的演进记录（transcript）专看**主线（mainline）**——即内核自身标记非 `branch` 的所有模型轮次（严格以内核结构标记为准，绝不靠任务键字符串形状推断）——通过不透明游标按从新到旧回溯切片，并在单页响应内按正序阅读顺序返回：`{rounds: [...], pagination: {next_before, has_older}}`，当 `has_older` 为 `false` 时 `next_before` 为 `null`；无法解析的 `before` 游标返回 `400 parameter_invalid`。演进记录始终是**分页滑动窗口**而非全量文档——由于 Run 不设轮次上限，这里的每条设计规则都确保单页查询开销与整次 Run 的总规模无关。

每一轮行的结构为 `{task_key, mainline, status, visibility, text_preview?, text_bytes?, usage?, error?, compacted_before?, pruned_before?, started_at?, completed_at?, calls: {count, items: [...]}, branches: [...]}`：

- `compacted_before` 与 `pruned_before` 出现与否直接标示上下文压缩截断点；
- `calls` 为本轮**读取**的工具调用行，按该轮次编号命名为 `r<n>t<i>`（注意一轮发出的工具调用携带的是其下一轮延续节点的轮次号：例如 `r1` 产生 `r2t0`，由 `r2` 读取它），其中 `items` 按顺序返回前 24 条，`count` 返回总数——内核单轮工具扇出可能宽达数百个，若只限制轮次条数而不限制单轮内联工具数，单个超宽轮次就会撑爆响应——每条工具项包含 `{task_key, tool_call_id?, name, tool?, status, is_error?, title?, metadata?, output_preview?, output_bytes?, started_at?, completed_at?}`（`name` 为模型调用时使用的名称；若使用了别名，旁侧的 `tool` 标明底层内核传输名——见[当前成员档案（Profile）](profile.md)）；
- `branches` 列出其下挂载了**可见（visible）**子分支的工具调用——例如 `delegate_task` 调用下的 `<call>-model-1`，或拥有子操作的父工具显式创建的子分支——绝不包含 `ask` 或 `spawn`（这两者的内部 `await` 均为 `hidden`，界面直接展示工具调用行本身即可）。

处于排队或运行中的轮次会实时展示它正在等待的工具调用，构成对话流末端的“当前进行时”。传入 `?prefix=<call>` 可使用完全相同的响应信封查询挂载在该工具调用下的子分支演进记录——按阅读顺序返回该分支的根节点与各轮次（每行 `mainline: false`），分页规则完全一致；若 `prefix` 不是当前 Run 中存在的调用键则返回 `404 not_found`。演进记录投影仅读取任务行的键、标记与读取列表，绝不扫描边表；需要查看完整节点与依赖边请使用下方的任务图接口。

无论何种密度，演进记录接口绝不加载完整正文大字段：预览切片在结果落库时即已预先生成，查看单个任务的完整输出始终走单任务接口 `GET …/tasks/{key}`。`visibility` 为 `hidden` 的任务在此处被彻底过滤省略——这正是 `hidden` 级别的唯一职责，也是客户端无法靠自身推算的一半规则；而 `visible` 与 `collapsed` 则属于展示建议，客户端可自行决定展开或折叠。

### 读取任务图 {#read-the-graph}

```http
GET /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/graph
```

全局结构图：一次性返回整次 Run 的 `{nodes, edges, mermaid}`，供调试、E2E 验收取证以及前端绘制工作流拓扑图使用（任务图可读，但不可从外部直接覆写）。

`nodes[]` 按编写顺序包含每一个任务（包括 `hidden` 隐藏节点，随行携带 `visibility` 供前端自行过滤），每项结构为 `{key, kind, lifetime, wake, status, visibility, deliverable, mainline?, error_key?, join?: {until: any | k, losers: cancel | run_out}, input_from, result_from, expansion_parent?}`。竞速组的屏障节点采用编写语法词表；`all` 扇出不生成屏障行，因此也不绘制屏障节点。`status` 与执行轨迹词表一致（使用 `waiting` 而非内部状态名 `queued`），所有标识符均为任务 key，绝不暴露数据库行 ID 或单表继承（STI）类名。每个模型轮次均包含布尔值 `mainline`：对话主线程为 `true`，分支或摘要器为 `false`。由于轮次键使用全 Run 递增计数器编号，请务必依据 `mainline` 字段而非键名格式来区分主线与分支。

`edges[]` 包含调度依赖边 `{from, to, structural}`，依次按终点（`to`）与起点（`from`）排序：表示 `to` 依赖 `from`，汇聚屏障（join）则在其所有入边依赖上应用 `until` 规则。布尔值 `structural` 始终存在：`true` 表示由编写顺序或分支展开确立的结构性放置边；`false` 表示由 `after` 或 `results` 显式附加的等待边或结果读取边。同一对节点至多出现一条边；若同时承担两种角色，则 `structural` 为 `true`。注意该标志不用于区分初始编写任务与运行期动态生成的任务。

每个节点的 `input_from` 与 `result_from` 均为有序任务键数组，为空时固定返回 `[]`。`input_from` 标明常规历史与素材来源（不承诺完整重放每个被引用模型的内部历史）；`result_from` 标明按结果信封读取的目标（不导入被引用任务的历史）。`expansion_parent`（存在时）标明动态生成当前任务的父任务键。生成归属关系与调度依赖边彼此独立；同一条依赖既可提供调度先后也可同时提供素材或结果，绘制拓扑图时应分别保留这几组独立语义。

#### 随工作动态扩展读取任务图 {#reading-it-as-work-grows}

任务图反映读取时刻当前已展开的结构。随着运行推进，依赖关系以及排队消费者的来源列表均可能动态演进；竞速胜出选择、上下文压缩与故障恢复同样会影响模型最终实际读到的内容——如需查看某一轮确切发送的内容，请读取 `GET …/tasks/{task_key}/request` 封存请求。任务图响应不包含任何提示词或工具结果正文。

读取任务图不会暂停执行：读取瞬间并发新增的节点会在下一次刷新时出现，且单次响应中的依赖边所引用的两端节点必定同时存在于该次响应的 `nodes` 列表中。

`mermaid` 字段是一段 `flowchart TD` 流程图源码，绘制所有节点与调度依赖边（不含素材来源线或生成父子线）：使用位置编号（`n0`…）作为图内节点 ID，将任务状态映射为样式类（`:::completed`），将最终交付目标绘为子程序双框形状（`[[…]]`），并对节点标签做严格转义清洗，确保任何任务文本都无法闭合引号或注入伪造连线。权限范围与执行轨迹完全一致：拥有浏览权限的主体即可读取；已软删除、跨账户或调用方无权读取所属会话的 Run 一律返回 `404`。接口仅返回 JSON（`mermaid` 只是其中的一个字符串字段）。

**Run 是通往所属会话的第二扇门**：会话支撑的 Run 在读写权限上与所属会话严格同构——被会话权限设为 `none`（隐藏）的主体访问任何 Run 路由（含列表）一律收到 `404`；设为 `read`（只读）的主体可读取轨迹、任务图、阶段进度与演进记录，但在所有写操作（追加步骤、解决等待、批准、拒绝、重试、放弃、压缩、四个生命周期动作、删除以及 Run 输入入口）上一律收到 `403 not_authorized`。独立 Run 不设单独的会话级访问载体，直接遵循所属工作区的读写权限规则。

### 列出 Run {#list-runs}

```http
GET /agent_api/v1/runs
GET /agent_api/v1/workspaces/{workspace_id}/runs
```

全局集合横跨调用方当前可读的所有 Run，可通过可选的 `workspace_public_id` 筛选单个可访问工作区；嵌套集合则直接通过路径锁定目标工作区。两者均遵循与单条读取完全一致的 Run 与会话访问权限规则。

每行包含 `public_id`、`workspace_public_id`、`status`、`created_at`、`turn`，以及可选的 `details_pruned_at`、`failure_reason` 与 `attention: {reason}`（`turn` 结构见上文）。列表接口不加载任何子任务；如需查看执行轨迹请单独拉取目标 Run。

| 查询参数 | 含义 |
| --- | --- |
| `status` | 逗号分隔的 Run 状态列表；包含未知状态会被拒绝 |
| `attention` | 传 `any` 筛选当前存在生效关注原因的 Run（包括仍在 `running` 的提问或审批） |
| `from`, `to` | 可选的创建时间范围，左闭右开（含起点 `from`，不含终点 `to`） |
| `answering_user_public_id` | 会话 Turn 上捕获的回答方用户 UUID |
| `agent_public_id` | 已捕获的回答方 Agent UUID 或独立 Run 创建者 UUID |
| `executor_public_id` | 保留任务上的目标执行器或当前认领执行器 UUID |
| `tool_name` | 保留工具任务的工具名称过滤（如 `terminal`、`bash`） |
| `kind` | `all`（默认）、`standalone` 或 `conversation` |
| `order`, `after`, `limit` | 通用键集游标分页参数 |

时间上下界各自独立可选，格式为 ISO 8601 时间戳；同时传入时 `from` 必须早于 `to`。回答方过滤（`answering_user_public_id`）会自动排除独立 Run。所有资源过滤均在内容权限校验之后、分页切片之前执行。执行器过滤匹配保留任务上的 `target_executor_public_id` 或 `claimed_by_executor_public_id`，同一个 Run 内命中多个任务时不会重复返回该 Run；任务重试可能会清除早先的认领者，执行明细被清理回收后则不再保留该关联；既无指定目标也尚未被认领的工具提供方池任务不会归属到任何池内执行器名下。执行器管理权或当前默认 Runner 设置均不会额外授予内容读取权限。

传入未知的 `status`、`attention` 或 `kind` 值以及格式错误的时间边界均返回 `400 parameter_invalid`。排序遵循 API 家族统一的键集规则（`order=desc` 表示按最新优先，游标内部绑定排序方向）。如需查询待裁决任务队列请使用[待处理关注项（Attention）](attention.md)；如需查看汇总计数与时间窗口统计请使用[工作用量报表](work-report.md)。

### 启动 {#start}

```http
POST /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/start
```

将状态由 `pending` 推进至 `running`：创建 Run 只是编写任务图，启动 Run 才会真正开始花钱执行——两步动作明确分离两种意图。状态不符时返回 `409`（`not_startable`）。

### 暂停与恢复 {#pause-and-resume}

```http
POST /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/pause
POST /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/resume
```

接受 `{force?: bool}`，默认为 `false`。

- **优雅暂停（默认 `force: false`）**仅停止**新任务调度**：已经在途运行的步骤继续跑完直至自然终态，其产出结果照常生效落库。
- **强制立即暂停（`force: true`）**：所有正在运行的模型步骤立即中止，并且——由于暂停**不是**失败——在全新执行代数（generation）下**重新入队等待**（唯有一个例外：已不再有任何活跃消费者等待的步骤——例如在中止窗口期内其所属竞速屏障恰好已结算的败北分支——会直接结算为 `canceled` 而非重新入队，避免在死分支上白花冤枉钱）；已挂起的等待任务（await）保留挂起槽位但冻结倒计时——在暂停期间时间静止（采用虚拟时钟：任何截止时间都不会在暂停期间过期，且暂停期间到达的人工解决请求仍按冻结前的截止时间正常校验并接受）——后台分离的子任务继续存活。

调用 `resume` 时，系统会先按暂停持续的确切时长将所有被冻结的截止时间等量向后顺延，再重新恢复时钟计时（从暂停态直接调用 `stop` 同样会先偿还这段暂停时差）。无论优雅暂停还是强制暂停，在调用 `resume` 之前都不会启动任何新任务；恢复时，先前被中止的模型步骤会重新生成，并将等候室中已绑定的介入输入（`steering` 行）一并排入新请求中：因此，“`pause(force: true)` + 提交一条 `steer` 输入 + `resume`”就是客户端可绑定到单个快捷键上的显式“立即停下，改做这件事”标准组合——注意介入输入只会落在无歧义的主线边界上（即即将运行的下一个主线模型轮次；若恢复时只有并行分支在跑，介入输入会继续保持绑定直至主线轮次到来）。对已处于优雅暂停的 Run 传入 `force: true` 会将其**升级**为强制暂停；对已暂停的 Run 再次发起普通暂停则返回 `409 not_pausable`。

### 停止 {#stop}

```http
POST /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/stop
```

接受 `{force?: bool}`，默认为 `true`（说停就停）：

- **强制停止（默认 `force: true`）**：排队中的任务立即取消，在途步骤与挂起的等待任务立刻进入终态，Run 经由 `canceling → canceled` 随各任务终态落地完成排空。
- **优雅停止（`force: false`）**：不再派发任何新的任务图节点，但允许已经派发的模型步骤与工具调用继续跑完（包括已就绪的模型调用尝试与尚未被认领的工具挂起槽位），保留其产出答案；已挂起的等待任务也继续等待回答或自然超时——唯有当最后一个在途节点结算完毕后，排空才算彻底收尾；中途再次携带 `force: true` 调用 `stop` 可立即结束等待。

`canceling` 排空阶段本身是有界的：有限挂起节点的时钟照常走字，任何持续超过 24 小时的排空（包括无限期协同等待挂起）都会由排空清扫器强制升级终结。首次执行 Stop 还会永久作废已完成 Run 名下尚未消费的结果与派生的下游请求，但不会改写其已公开发布的回答或 `completed` 状态。对已经终结且执行过停止的 Run 重复调用返回 `409 already_terminal`。

待消费的派生输入会被直接移除；已启动但尚未交付的补充回复及其下属工作会按精确的源所有权级联取消（包括跨子会话的派生请求）。已经合并消费了多个兼容独立工作方最终结果的汇总回复归接收方会话所有：事后停止其中某一个源执行既不会撤回已被读取的结果，也不会中断该合并回复；停止接收方会话本身仍会正常停止其自有工作。合并回复的 `callback_sources` 精确记录所消费的每一份结果，不绑定单一发送方所有权。Stop 操作会立即入队一条有界的、定向追踪源所有权的异步恢复提示（穿透已完成的中间层所有者）；即便该提示意外丢失，既有的周期性恢复任务也会兜底收敛，无需干等定时巡检才能触发取消。

### 删除 {#delete}

```http
DELETE /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}
```

软删除（soft delete）：该 Run 立即从所有产品界面与查询接口中隐去，底层数据库行在 30 天后物理回收。对仍在运行中的活跃 Run 调用删除会拒绝并返回 `409 run_busy`——停止运行必须显式调用 `stop`，绝不能变成隐藏记录时的隐式副作用。

### 读取阶段进度 {#read-the-phases}

```http
GET /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/phases
```

回答“整体跑到了哪一步”，完全从既有记录实时派生，不额外存储冗余状态：返回 `{phases, current, background, spend}`。之所以命名为 `phases` 是为了做到一词一义——`progress` 一词已专门用于执行器平面的瞬态进度流（见 `executor.md` 的进度章节及 `items: progress` 订阅）。

每一个 **阶段（phase）** 对应客户端编写信封中的一个顶层步骤，按写入顺序从命令回执的 `steps` 镜像树读取，结构为 `{label, keys, done, total, status}`：其中 `label` 为步骤 key（并行扇出则以 ` · ` 拼接各成员 key），`done` / `total` 为已结算键数与总键数，`status` 取 `waiting | running | awaiting_human | needs_approval | completed | failed` 之一；内核在运行期自动展开的所有后续轮次（工具扇出、延续轮次、编排子工作）均通过向前回溯其来源链归并计入它所延伸的那个命名阶段内部。`current` 为首个尚未完成阶段的下标索引（全部完成时为 `null`）；`background` 列出无人同步等待的后台分离末端——包含仍在运行待结算的节点，以及在主回复定稿后已通过邮件投递的节点（`{key, status, result_delivered_at?}`）。

`spend` 汇总整次 Run 的所有用量回执（`input_tokens`、`output_tokens`、`cache_read_tokens`、`cache_hit_rate`——即缓存读取占输入 token 的比例，保留六位小数，无输入时为 `null`——以及 `cost_amount` 与 `cost_unit`，其中计费单位仅当所有已定价回执单位完全一致时才返回，否则为 `null`）；`by_model` 则按每张回执记录的实际模型拆分同一批用量——`{"<provider>/<model>" => {input_tokens, output_tokens, cache_read_tokens, cost_amount, cost_unit}}`（同样仅当该模型下所有已定价回执单位一致时才给出 `cost_unit`）——因此即便某一步骤因故障恢复策略（包括结果邮件回退切换）切到了另一个模型重跑，也能直接看清每个模型各自花了多少，无需调用方重新计价。命令回执在 24 小时后过期清理；回执已过期的早期阶段不再渲染。

### 重放事件流 {#replay-the-event-feed}

```http
GET /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/events?after=&limit=
```

持久事件重放窗口（`limit` 范围 `1..200`，默认 `100`），返回 `{ events: [...], pagination: { next_after, watermark } }`。游标是不透明字符串，客户端必须将其与所属宿主身份绑定保存。格式错误的游标或来自其他事件平面的游标返回 `400`（游标前缀本身不绑定单个具体宿主实例）。留空 `after` 从当前保留的最早一条事件开始读取；`watermark` 为已提交的最大分配序号，即使事件项过期清理也依然保留。若返回空页但 `watermark` 大于客户端已消费的最后序号，说明中间历史已过期，客户端必须从持久化任务状态执行全量刷新，此时 `next_after` 为 `null`。完整的事件类型词表详见[Run 事件与流](run-feeds.md)。

### Run 自有的输入等候室 {#the-run-s-own-waiting-room}

```http
GET    /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/inputs
POST   /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/inputs
PATCH  /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/inputs/{public_id}
DELETE /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/inputs/{public_id}
POST   /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/inputs/reorder
```

独立 Run 的输入入口：将会话的输入等候室契约（[会话输入（Inputs）](conversation-inputs.md)）原样托管在独立 Run 自己的地址下——相同的 HTTP 动作、相同的 `Idempotency-Key` 幂等契约、相同的 `202 {input}` 响应与 `input_queue {limit, held}` 容量结构。可选的 `speaker_public_id` 用于指定提交方 Agent 管控的渠道发言人，归属与重放规则同会话输入一致，不会改变正在运行的执行的主体权限或已捕获的记忆主体。

由于独立 Run 本身已经在执行回复过程中，此处仅接纳 `kind: message` 与 `role: user`，且拒绝任何试图指定模型或提示词组装的字段——传入 `model`、`configuration`、`context_mode`、`history`、`reasoning_replay`、`inline`、`visible_in_context` 或两个新鲜度围栏字段均会返回 `422 validation_failed` 并指明违规字段名。

- `delivery_mode: steer` 会绑定到该 Run 唯一的轮次上（`state: steering`），并在**下一个**无歧义的主线模型边界处作为用户的尾部追加消息按队列顺序落地。
- `steer_now` 可在在途工具工作完成前提前插入一个主线模型边界，并生成真实的在途状态回执；原有工具任务继续在后台运行，仍会在最终回复交付前完成汇合。
- `queue` 作为该 Run 的**后续追问（follow-up）**，在任务图进入静默收敛态（quiescence）时绑定，并必定在轮次形态进入 `completed` **之前**落地——一旦看到 `completed`，就意味着队列此刻已完全排空。排队追问可携带 `attachments`（无论是否附带正文文本）：若下一轮所选模型支持图片输入则以原生多模态块发送，否则退化为常规附件索引行。持久化落地记录会保留这些图片以供重试与历史重建使用，而压缩摘要仅读取其指针；显式指定 `delivery_mode: steer | steer_now` 仍禁止携带图片附件，返回 `attachments_not_steerable`。

输入队列容量上限为 16（超限返回 `409 input_queue_full`）；已进入终态或正在取消排空的 Run 返回 `409 run_settled`；会话托管 Run 的输入入口归属其会话，访问此处返回 `409 conversation_hosted` 并附带 `conversation_public_id` 与 `turn_public_id`。已进入 `steering` 绑定态的介入输入仅允许通过 `PATCH {input: {delivery_mode: "steer_now"}}`（可配合 `expected_lock_version`）提速升级时机，其正文内容保持锁定不可修改（其他编辑返回 `409 steering_held`）；对其执行 `DELETE` 即取消该介入输入。

介入输入落地后，封存请求即为完整审计凭据，且该模型轮次会将已落地的消息保存为自身的 `steers` 消息体——无论是后续轮次历史重放、剪枝轮次按行重组还是摘要器渲染，都会在该轮模型回答之前将每条介入输入还原为独立的 `user` 消息段（与线上实际发送字节一致）——后续对该轮执行重试或强制暂停后恢复时，已落地的介入消息会保留在新到达的介入输入之前，绝不会把旧 Input 重复物化第二次。落地时发出 `input_materialized{input_public_id, task_key, run_public_id}` 指明落入的轮次；若 Run 终结时仍有已绑定但未落地的 steer，系统会将其退回队列（发出 `input_edited{reason: steer_target_settled}`）并继续在此处保持可读。

### 读取单个任务 {#read-one-task}

```http
GET /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/tasks/{task_key}
```

对于带有结构化字段的 `ask` 任务，响应还会额外暴露已捕获的 `fields` 定义，详见[结构化类型问题](run-steps.md#typed-questions)。

单任务详情读取返回执行轨迹行加上该任务的完整内容：

- 完整的 `output` 纯文本（已完成 Run 的最终回答就存放在其 `deliverable_task_key` 对应的任务上，此处即为标准提取路径）以及 `output_preview`（与已结算事件流条目携带的有界预览一致，确保事后挂载的读取方能渲染出与实时订阅者相同的预览；未生成输出时省略）；
- `content` 与 `structured_content` 块——其中 `content` 可能包含指向捕获产物的 `resource_link` 块，可通过 `GET /agent_api/v1/uploads/{public_id}/bytes`（见 `uploads.md`）下载原始字节；
- 执行器提交结果时附带的 `title` 与 `metadata`（其中 `metadata.checkpoint` 为保留键，原样记录 Runner 在执行调用前的环境快照——见[执行器宣告](executor.md)）；
- 任务**编写时**携带的 `prompt`（适用于任何编写了提示词的任务类型，内核自动拼接的延续轮次无此字段）、`raw` 模式下模型轮次编写时携带的 `instructions`（未传时省略），以及工具任务受命执行的 `tool_input`。执行轨迹列表（trace）有意省略了这些大字段：轨迹列表只回答“有哪些任务”，单任务读取才回答“具体执行了什么参数与产出了什么”（既然它本就会返回揭示度更高的完整输出，自然一并返回调用参数以供界面完整渲染）。

模型轮次还会返回：

- `request_bytes`：封存请求体的存储字节大小，使按轮次绘制上下文体积曲线只需每轮一次轻量读取而无需加载完整请求体（其他任务类型以及尚未调度的轮次无此字段）；
- `tool_definitions`：该轮次冻结的完整工具声明，采用与 Agent 档案完全相同的 Schema 格式及规范化 JSON 1 MiB `tool_definitions_bound` 上限，包含内核别名的 `canonical`、`params`、`omit` 映射信息以及 `defer_loading` 展示注解。`[]` 明确表示无任何可用工具。该字段在轮次调度前即可读取，不受后续档案修改影响，其他任务类型与轨迹列表行中均不含此字段。（注意步骤总载荷与冻结执行上下文仍各自维持独立的 1 MiB 聚合上限，单字段上限不会放大外层总上限。）`tool_definitions` 代表该轮次获准调用的权威集合；而封存供应商请求中的 `tools` 可能会省略延迟加载 Schema、省略空技能目录，或在 `tool_choice: none` 下保留上一轮历史工具，两者并不等价。若因历史明细清理导致缺少声明凭据，切勿将其误判为空工具集；已被清理回收的执行明细会按既有契约返回 `410 execution_details_pruned`。

工具任务在声明它的模型轮次可用时还会返回 `declaring_task_key`：读取该声明轮次即可获取其冻结的模型与 `tool_definitions`（嵌套调用的工具声明可能比种子轮次更窄；切勿从任务键拼写规则反推此关系，也切勿把缺失该键视作允许直接借用种子轮次的声明）。

### 读取任务的封存请求 {#read-a-task-s-sealed-request}

```http
GET /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/tasks/{task_key}/request
```

调试取证入口：原样返回该模型轮次封存请求时的精确内容 `{request: {entries, request_options}}`——`entries` 按实际顺序逐条列出（会话支撑 Turn 的首轮 `r1`：提示词槽位块、记忆、历史、内联前缀、当前输入；`default` / `assembly` 下独立 Run 的种子轮：创建者槽位、工作区记忆、提示词正文；延续轮次：上一轮的封存前缀加上本轮结果），`request_options` 则包含当轮发出的 `tools` 以及 `raw` 模式下的 `instructions`。数据直接从封存消息体还原，绝不重新动态组装，也不夹带任何额外字段。没有封存请求的任务（如工具任务，或从未进入调度的模型轮次）返回 `404 request_not_sealed`。具备浏览权限即可读取；开发工具 `rho request RUN KEY`（`rho-dev`）可直接打印该内容。

### 回答等待任务 {#answer-an-await}

```http
POST /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/tasks/{task_key}/resolution
```

对于带有[结构化类型字段](run-steps.md#typed-questions)的提问，通过 `answer` 提交回答：

```json
{"resolution_token":"the authored ask token","answer":{"enabled":false,"count":0,"format":"pdf"}}
```

回答模型自己发起的 `ask` 时无需传入 `resolution_token`。成功解决要求提交的 `answer` 完全匹配已捕获的字段定义。`answer` 不能与非空 `content` 或显式传入的 `structured_content` 混用，也不能用于未定义类型字段的普通提问。不合法的回答返回 `422 invalid_ask_answer`，任务继续保持待答状态。Nexus 会从同一份 `answer` 同时生成规范化 JSON 模型文本与结构化结果：单任务详情将前者作为 `output` 返回，将原始对象作为 `structured_content` 返回。合并存储的结果沿用既有的 1 MiB 上限；普通工具调用中 `structured_content` 仅供 UI 消费的语义保持不变。传入 `outcome: failed` 时可附带常规说明文本 `content` 而无需提供 `answer`。已终结任务的重复提交保持幂等无副作用，且截止时间过期检查始终优先于回答校验。追加入口的原子 `resolve` 条目同样支持 `answer`，若校验失败会连同随附追加的步骤一并回滚。

回答挂起中 `await_task` 的完整请求体为 `{ resolution_token?, content?, structured_content?, answer?, outcome?: completed|failed }`。这是**面向成员的入口**：供控制台或具备工作区写入权限的成员调用。`resolution_token` 只是**第二因子**而非独立身份凭据：请求本身像其他所有写操作一样经过工作区范围校验与成员身份鉴权，令牌仅用于证明当前调用方确实是当初获发该等待任务回执的一方。因此，对于内核代为种下的等待任务（即模型自身的 `ask`，创建时本就未签发任何令牌）应当**省略**该令牌，工作区写入权限即为完整授权。由内核内部持有的任务观测 `wait` 与 `spawn` 即时等待不向外部签发令牌，因此不可通过此入口手动解决。

系统会如实记录**由谁作答**：结算生成的 `task_status` 事件项携带 `resolved_by: {kind: "human" | "agent", public_id, handle}`——记录当前操作用户的类型、公开 ID 与可读 `@handle`，与审批来源记录体例一致，既不加冗余表列也不经过代理转手（子会话回复转发在同一字段上记为 `{kind: "conversation", public_id}`）。

在由 **Agent 创建**的 Run 上，模型发起的 `ask` 同时也会带着 `prompt` 列在该 Agent 的执行器收件箱中——这只是一条提醒“正在等待人类作答”的通知项，绝不可在收件箱接口认领或提交（[执行器收件箱](executor-inbox.md)）；本接口才是回答一切 `ask` 的唯一入口，重复提交第二次回答会幂等返回 `200` 及任务当前状态（`idle`）。而在由人类成员直接创建的 Run 上，`ask` 不投递给任何执行器，因此不会出现在任何收件箱中。

状态码规则：传入错误令牌、或向已签发令牌的等待任务漏传/错传令牌返回 `409 stale_claim`；任务尚未派发就绪时提前作答返回 `409 task_not_running`（防止提前完成导致下游依赖乱序释放）；`outcome` 取值不在 `completed | failed` 之内返回 `422 invalid_outcome`；结果体积超过 1 MB 返回 `422 result_too_large` 且保持原挂起状态不变。**截止时间永远优先**：在挂起过期之后才到达的回答会直接将任务结算为 `timed_out`（`error.key: await_timeout`）并丢弃所提交的内容——绝不允许超时后悄悄算作成功。显式声明为 `indefinite` 的客户端协同等待没有过期时间，但其令牌校验、当前写入权限与取消围栏依然严格生效。

### Runner 提交结果的入口 {#where-a-runner-answers}

Runner 的任务认领与结果提交专属于**执行器平面**（[执行器收件箱](executor-inbox.md)）：成员平面凭据无法访问那两个接口，而独立 Runner 同样不持有任何成员平面凭据。

## 工具 {#tools}

有关内核工具目录（`GET /agent_api/v1/tools`）、步骤如何导入工具、Runner 环境发现、延迟加载工具搜索、所有工具共用的结果信封、`skill` 工具以及内核命名注册表，请参阅[Run 工具目录与别名](run-tools.md)。

## 裁决动作 {#adjudication-verbs}

### 重试失败任务 {#retry-a-failed-task}

```http
POST /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/tasks/{task_key}/retry
```

通过在全新执行代数（generation）下重新运行来裁决未解决的失败任务（旧代数迟到的陈旧结果一律作废不再生效）；处于 `needs_attention` 的 Run 随之恢复为 `running`。唯有处于 `failed` / `timed_out` / `uncertain` 且尚未解决的任务才允许重试，否则返回 `409 not_retryable`——屏障任务（`join_task`）与委派追踪任务（`delegation_task`）自身没有独立执行体可供重跑，始终返回 `not_retryable`（失败的屏障通过 `abandon` 或追加修复步骤处理）。

重试失败的模型任务时，可通过 `{ "model": { "model": "provider/model", "reasoning_enabled": true, "reasoning_effort": "low" } }` 指定替换模型或推理参数：若嵌套 `model` 对象仅包含控制开关（如 `reasoning_enabled: false`），则保持当前模型引用不变；在同一模型上省略控制项或传 `null` 会保留当前控制值，而改换不同模型时未指定的控制项则采用新模型的默认值。任务的提示词、工具集、生成配置与依赖关系均完整保留。重试仅重跑当前这一个节点，绝不会重复执行已完成的工具或重新发起另一份子会话请求。上一轮失败留下的残余输出、错误信息与结果摘要（`result`）会被一并清除，确保重跑时绝不会读到陈旧的拒绝记录；遭到供应商拒绝（`model_refused`）或过载（`provider_overloaded`）的步骤均通过此接口在原模型或人工指定的新模型上重试。显式重试即使在已耗尽或曾被拒的模型路由上也会创建一次全新的有界调用；若指定替换模型，该模型必须满足当前执行已捕获的模型/供应商约束。历史调用记录、已捕获的回退列表以及原执行截止时间均予保留（结果回执邮件同理），此前自动回退已消耗过的路由继续排除在自动回退之外。

因 `conversation_cost_limit_reached` 被拒的任务即便声明的 `on_failure` 为 `absorb` 或 `propagate`，依然可正常执行重试修复：请先调高或清除[会话成本上限](conversations.md#cost-limits)，再重试同一任务。未调整上限前直接重试会再次被同一道准入守卫拦下。修改成本上限本身不会自动恢复已暂停的 Run，也不会复活已停止的工作。

### 放弃失败任务 {#abandon-a-failed-task}

```http
POST /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/tasks/{task_key}/abandon
```

以放弃该节点的方式完成裁决：任务被标记为 `abandoned`，普通下游依赖越过它继续推进，汇聚屏障按各自的模式重新核算，待进入静默收敛态时如实判定最终交付目标。Run 的下一状态在同一次提交内当场判定：若被放弃的恰好是唯一的最终交付目标，Run 会立即进入 `needs_attention`（原因 `deliverable_unresolved`），绝不会闪现短暂的 `running` 状态而误导收敛器重开会话轮次；若图中仍有剩余工作可跑，Run 则恢复为 `running`。状态不符时按与 `retry` 相同的条件返回 `409 not_abandonable`。

### 批准挂起调用 {#approve-a-held-call}

```http
POST /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/tasks/{task_key}/approve
```

审批人的放行指令：将停留在 `needs_approval` 的工具调用通过与 `bypass` 直通模式共用的唯一放行出口推进至下一阶段，并通过寻址层重新核验准入时锁定的目标（修改宿主当前的默认 Runner 绝不会改变已锁定调用的目标）。如果同一目标执行器上该工具的 `effect_profile` 在挂起等待期间发生了变化，该调用会带着新的副作用画像**重新回到 `needs_approval` 挂起**并重置挂起时钟，确保审批人在看清最新副作用画像之后再做决定（返回 `200`，任务状态仍为 `needs_approval`）。否则返回 `200`，任务推进至 `dispatched`（内核工具则为 `running`），并记录 `approval: {origin: human | agent, decided_by, decided_at}`；若目标 Runner 已不再提供该工具名，则按任务自身的 `on_failure` 直接以 `tool_not_served` 标记失败。

仅当任务在截止时间前处于 `needs_approval` 时才允许批准，否则返回 `409 not_awaiting_approval`。若调用到达时已达到或超过截止时间，即使后台超时清扫器尚未扫到，本接口也会先按任务的 `on_failure` 提交 `timed_out`（错误键 `approval_expired`）再返回 `409`——既不会派发执行，也不会重置时钟或写入审批决定。挂起时长遵循 Run 的虚拟时钟，暂停期间不消耗审批等待时间。Run 必须处于 `running | paused | needs_attention` 之一，否则返回 `409 not_adjudicable`（处于 `needs_attention` 的 Run 可正常批准工具，但不会顺带解除自身的失败挂起）；无工作区写入权限返回 `403`——任何拥有工作区写入权限的主体（包括代表人类行事的 Agent）均可担任审批人。

### 拒绝挂起调用 {#deny-a-held-call}

```http
POST /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/tasks/{task_key}/deny
```

审批人的否决指令：该工具任务以 `approval_denied` 失败，可选文本参数 `reason`（截取前 256 字节）写入 `error.detail`，同时记录 `approval: {origin, decided_by, decided_at}`，并按该任务自身的 `on_failure` 决定后续级联行为——模型自动生成的工具调用策略为 `absorb`，因此下一轮模型会读到 `<tool_use_error>This tool call was declined by the approver; do not run it again unchanged. (approval_denied) reason</tool_use_error>` 并自行调整方案；客户端编写为 `halt` 的步骤则会使 Run 进入 `needs_attention`（`halt_failure`），若后续对其执行 `retry` 则会在再次启动时重新进入审批挂起。成功返回 `200` 及失败后的任务视图；截止时间检查、`409` 与 `403` 规则与 `approve` 完全相同（超时后的迟到拒绝同样保留 `approval_expired` 且不记录审批决定）；`reason` 非字符串返回 `400 parameter_invalid`。

### 取消分支 {#cancel-a-branch}

```http
POST /agent_api/v1/workspaces/{workspace_id}/runs/{run_id}/tasks/{task_key}/cancel
```

面向用户的分支级取消：按模型视角看到的任务键——即 `delegate_task` 调用本身的 key（如 `r3t1`），或挂载在其下的任意分支子任务 key——终止由**模型**启动的分支工作，沿该分支的所有后代向下遍历，并在遇到任何主线轮次或汇聚屏障时立即止步，绝不触碰主线与屏障。每一个被取消的任务行都结算为 `canceled`，同时打上 `failure_resolution: canceled` 与 `error.key: task_canceled`：这是唯一一种**自带已解决印记**的取消操作，因此同步等待该分支的上层轮次会立即继续推进并读到 `<task_result … status="canceled">(task canceled by the person)</task_result>`；后台分支的取消结果也会照常投递——`turn` 生命周期通过 Run 内唤醒交付，`conversation` 生命周期则在主回复定稿后通过回执邮件交付。排队与挂起中的行当场结算；正在运行的模型轮次在当前提交收尾后进入终态并由收敛器应用。成功返回 `200` 及任务投影；对主线轮次或主线并行扇出成员调用返回 `409 not_a_branch`（停止主线请使用 Run 级的 `stop`），分支已终结返回 `409 already_terminal`，Run 已终结返回 `409 not_adjudicable`，未知任务键返回 `404`。

### 会话接缝否决权 {#the-seam-s-veto}

在会话托管的 Run 上，一旦所属 Turn 当前激活的候选回答（variant）已不再是本 Run 对应的那一份——例如人类成员手动编辑了挂起中的轮次，替该 Run 给出了最终答案——此后对该 Run 调用 `retry`、`abandon` 或试图解除挂起的任务追加一律返回 `409 not_adjudicable`。此时该 Run 的挂起状态保持冻结，绝不会在人工编辑背后偷偷重开轮次；待会话收到下一条新输入时，系统会将该旧 Run 以 `replaced` 原因正式停止。

## 步骤 {#steps}

有关步骤语法及其四个动作、`after` 与 `results` 如何读取前置工作、`lifetime` 与 `wake`、展开工具调用的轮次驱动器以及步骤编译生成的任务类型，请参阅[Run 步骤语法](run-steps.md)。

## 编排 {#orchestration}

有关内核编排工具（`delegate_task`、`wait`、`ask`、`spawn`、`send`、`status`、`cancel` 等）以及通过任务级子操作 API 编写同等工作的 Agent 侧代码路径，请参阅[Run 编排工具](run-orchestration.md)。

## 上下文压缩 {#compaction}

有关单轮内请求超限时的自动与手动修复机制——剪枝分支、内核摘要器、Agent 自有委托工具以及手动 `compact` 接口——请参阅[Run 上下文压缩](run-compaction.md)。

## 状态与失败 {#statuses-and-failure}

有关每个任务状态的准确语义、三种失败策略与关注挂起、全部类型化错误键以及 Run 状态与请求信封上限，请参阅[Run 状态与失败策略](run-statuses.md)。

## 审批与生命周期钩子 {#approval-and-hooks}

有关每一次工具调用必经的审批阶段——审批模式、来源规则、挂起机制与通配规则语法——以及配置声明围绕会话轮次调度的生命周期钩子，请参阅[Run 审批规则](run-approval.md)。

## 提示词缓存 {#prompt-caching}

整个延续轮次链从底层数据结构起就是围绕提示词缓存复用（prompt-cache reuse）设计的，绝非事后打补丁式地塞几个断点——因为带工具的 Run 每一轮都会把整段历史前缀重新发给模型，缓存命中率直接决定了主要成本与首字延迟。

### 分段顺序即缓存契约 {#the-segment-order-is-the-contract}

严格按稳定性从高到低排列：最前端是工具列表（所有供应商协议均将其渲染在最前面），接着是系统指令字段（当通道支持独立系统字段时，如独立 Run 的 `instructions`），随后进入消息列表——依次为固定提示词槽位块（Agent 的 `system_prompt`、工作区的 `character`、人类的 `persona`）与组装轮次首部的记忆块，再往后是历史记录（按先前各轮请求实际发出的原貌重放，含其前置引导语），接着是当前轮次自身的内联前置与尾部块，最后才是本轮用户输入与任何介入输入（[会话（Conversations）](conversations.md)中的默认模板章节）。历史重放严格保持先前每一轮发送时的消息切分——前置引导语留在原位，轮次请求中各自独立的 `user` 消息（每条投递结果、中止标记、每条介入输入）各自保持为独立消息，相邻文本块合并进同一条消息但绝不折叠压扁成单个字符串——因此在任何供应商协议上，下一轮请求都精确等于上一轮完整请求外加本轮新增尾部。提示词缓存本质是**严格前缀匹配**——哪怕改动前面一个字节，其后所有缓存全部失效——为此以下三条铁律死守前缀前端不动：

- 工具列表在编译期按规范顺序确定性排序，避免集合顺序波动导致缓存前缀最前端整体失效；
- 系统块内严禁夹带易变字节（当前时间戳、临时工作目录、单次请求 ID 等动态信息一律放入后面的普通消息中）；
- 一切动态增长的内容一律落在最后一个稳定分段之后的**后缀区（suffix zone）**——正因如此，运行期到达的介入输入（steers）永远追加在末尾，绝不向前插队拼接。

在直连 Anthropic Messages API 通道上，Nexus 显式放置两个缓存断点标记；在 OpenRouter 的 Claude 路由上，Nexus 发送单个请求级 `cache_control`，由供应商随对话增长自动将断点推进至最后一个可缓存块。详见 [OpenRouter 提示词缓存指南](https://openrouter.ai/docs/guides/best-practices/prompt-caching)。

### 缓存断点标记落点 {#where-the-markers-land}

稳定前缀断点落在供应商协议的最后一个系统块上（当存在独立系统字段时）；否则落在“槽位 + 记忆”前缀的最后一项上——即消息列表开头连续的 `system` 角色条目加上紧随其后的至多一条 `user` 角色条目（存在记忆时即为记忆块）——完全根据封存列表的角色结构动态判定，绝不依赖额外存储的计数字段。该断点将工具列表、槽位块与记忆一次性缓存起来，所有随轮次增长的内容（对话历史、本轮内联引导语与当前输入）均排在它后面：若连续 `system` 条目之后紧跟的是 `developer` 角色条目（最老一轮重放的前置引导语），稳定断点即截止于最后一条 `system` 条目；若自定义 `assembly` 模板将每轮动态文本放在最前面且前方无记忆块，调用方自己的首条 `user` 引导消息会被打标并导致每轮移动前缀（这是模板编写者自己的选择）；而以压缩摘要开头的轮次则会将稳定断点打在该摘要块上（每次触壁压缩仅发生一次）。

滚动的**尾部（tail）断点**落在最后一条输入条目上，将本轮完整的已定稿前缀缓存起来供下一轮直接命中。由于推理思考块（thinking block）在协议上严禁打缓存标记，当末尾恰好是推理块时会**跳过**打标而非发出非法请求——这是唯一的跳过情形：尾部断点落在该重放推理块下方的输入项上，供应商仍会将推理块保留在缓存前缀内。

### 缓存生命周期档位 {#the-tier}

主会话轮次、直接回复与重新生成使用 1 小时缓存档位；并行分支、子智能体、独立 Run 与直接模型请求（`InferenceRequest`）使用 5 分钟档位；上下文压缩摘要任务跳过缓存写入。在宣告支持 `configuration.prompt_cache_ttl` 的路由上，调用方可针对合资格请求显式覆盖缓存存活时长；直连 Anthropic 的两个断点标记共用所选时长。

第一轮从诞生起即采用标准消息结构，因此首轮即可写入缓存，第二轮立即命中读取。每一轮的 `usage` 事件项均携带 `cache_read_tokens` 与 `cache_creation_tokens`，从演进记录本身即可直观核验缓存复用收益。

## 事件与流 {#feeds}

有关 Run 的持久化事件流、其记录的每一类事件项以及自有频道上的瞬态演进记录流与进度流，请参阅[Run 事件与流](run-feeds.md)。会话托管的 Run 则将事件记录到所属会话的事件流中（[会话事件与实时流](conversation-feeds.md)）。

## 发现未完成的 Run 候选 {#discover-unfinished-run-candidates}

### 端点 {#endpoint}

`GET /agent_api/v1/run_candidates` 运行在成员平面上，遵循常规的工作区与会话读取权限规则。已归档会话中的未完成 Run 同样可被发现。

### 请求 {#request}

`agent_public_id` 选择回答方 Agent，默认为当前发起调用的成员自身。`after` 为上一页响应返回的不透明游标。该接口不提供调用方自定义页大小参数：每次请求在应用过滤条件前最多扫描 50 条源 Run 记录。

### 响应 {#response}

```json
{
  "runs": [{
    "public_id": "…",
    "workspace_public_id": "…",
    "conversation_public_id": "…",
    "turn_public_id": "…",
    "status": "running"
  }],
  "pagination": { "next_after": "…" }
}
```

返回的候选为当前处于 `running`、`paused` 或 `needs_attention` 的会话托管 Run。由于每次扫描有界，单页可能在 `runs` 为空数组的同时仍返回非空的 `next_after`；请持续翻页直至 `next_after` 为 `null`。游标固定了本次扫描的上界，并与当前调用方身份及 Agent 过滤参数绑定；开始新一轮全量扫描时请省略 `after`。返回结果反映读取当下的实时状态而非跨页事务快照，执行恢复动作前请先单独重读目标 Run 详情。该发现接口本身不会自动恢复执行，也不替应用决定恢复策略。

### 状态码 {#status-codes}

返回单页结果（含空页）时状态码为 `200`。格式错误的 Agent UUID 或无效游标（包括被其他调用方或不同过滤条件复用的游标）返回 `400 parameter_invalid`。遵循标准的成员平面鉴权与速率限制规则。
