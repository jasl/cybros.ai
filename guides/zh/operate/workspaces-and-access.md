# 工作区与权限控制

工作区（Workspaces）用于在同一个账户（Account）内组织协同工作。它们不是多租户隔离边界：账户内的每位成员都是受信任方，访问控制负责决定每位成员可以读取和修改哪些内容。

## 工作区 {#workspaces}

每一次会话（Conversation）、运行（Run）与直接模型请求（InferenceRequest）都严格归属于唯一一个工作区。Nexus 不会预先创建默认工作区。

- 每个工作区有且仅有一位人类**所有者（owner）**，并设有一个访问模式：**Private**（私有，仅所有者及其负责的 Agent 可访问数据）或 **Account-wide**（全账户共享，每位成员及其负责的 Agent 均可使用其数据）。无论哪种模式，工作区的管理权始终归所有者一人独有。
- 在 Nexus 浏览器中点击 **Workspaces → New workspace** 即可创建归属于你的工作区，默认选中 **Private**。
- 若要重命名你名下处于活跃状态的工作区，在工作区列表对应行的 **Action** 列点击设置图标，进入 **Settings** 修改名称后点击 **Save changes**；你也可以[通过 API 重命名工作区](../reference/agent-api/workspaces.md#update)。
- Agent 会自动创建属于自己的**专属（dedicated）**工作区，所有者归属该 Agent 的人类负责人（steward），并打上该 Agent 的标识符标记。专属标记会拦截其他不同标识符 Agent 的写入操作，但本身既不额外授予数据访问权，也不赋予管理权。当未选定任何工作区时，`rho` 会自动创建一个专属工作区。
- 工作区所有权可以移交给同一账户内的另一位活跃人类成员；所有权转移不会改变任何历史记录的原始创建者归属。
- 工作区支持**归档（Archive）**——相当于可随时恢复的回收站，归档期间一切数据只读不可写——或**删除（Delete）**，删除后将从所有界面与接口中彻底消失。移除任何一位人类成员前，必须先将其名下所有未删除的工作区转移给他人或执行删除。

## Agent 消息通信策略 {#agent-messaging}

工作区内的每个 Agent 默认处于 **Public**（公开）通信模式：其他所有符合条件的 Agent 均可通过 `send`、`request` 与 `spawn` 向其发起调用，或与其建立[双边会话链接](../reference/agent-api/conversation-links.md)。工作区所有者可以将指定 Agent 设为 **Private**（受限），并精确勾选允许主动联系它的发送方 Agent 列表。该策略绑定在**接收方 Agent** 上：允许 A 联系 B 并不自动允许 B 反向联系 A。每个 Bot 都保有各自独立的身份（即便由同一个 `rho` 实例承载也是如此）；任何 Agent 始终允许联系自己。

1. 在 Nexus 中打开目标工作区，选择左侧栏 **Settings**，再点击 **Agent messaging → View messaging settings**。
2. 在 **Agent to configure** 下拉框中选择目标接收方 Agent，点击 **Choose agent**。
3. 选择 **Public** 或 **Private**；在 **Allowed senders in Private mode** 下勾选允许在受限模式下联系它的发送方 Agent，最后点击 **Save messaging settings**。

切换回 **Public** 时，系统会保留已保存的受限发送方白名单，但对所有符合条件的 Agent 放行；日后再次切回 **Private** 时原有白名单立即重新生效。白名单为空的 **Private** Agent 仅接受来自自身的调用。此前已经受理的请求会继续执行完毕，其结果回执也无需反向通信许可即可正常送回。上述通信控制不会改变谁能读取会话、查看历史或停止运行；下文的会话级访问控制与之相互独立。[消息策略 API](../reference/agent-api/workspaces.md#read-messaging) 暴露了完全一致的策略读写能力及工作区乐观锁版本号。

## 会话级访问控制 {#conversation-access}

在所属工作区访问权限的前提之下，每条会话都带有一个针对未单独点名成员的默认权限级别（`full`、`read` 或 `none`，新建时默认为 `full`），以及按具名成员逐条配置的权限项。会话的创建者与默认应答 Agent 始终通过派生规则天然拥有 `full` 权限。

| 权限级别 | 效果 |
| --- | --- |
| `full` | 完整读写权限，包括修改该会话自身的访问权限列表 |
| `read` | 所有读取操作正常返回；所有写入操作均以 `not_authorized` 显式拒绝 |
| `none` | 会话对该主体完全隐身：列表、详情文档、轮次、事件流、输入与关联运行均表现为资源不存在 |

访问权限可在创建会话时指定，也可由同时具备该会话 `full` 权限及所属工作区写入资格的成员通过会话权限接口整表替换；仅持有 `read` 权限的成员绝无法自行提权。分叉（fork）或侧边分支（side）会话会在分叉瞬间完整拷贝源会话当时的权限行。每次权限变更都会记录一条注明操作者及其主体类型的 `access_changed` 事件。

内核自身的投递行为不受这套成员平面规则限制：应答 Agent 写入自身轮次、任务回执作为内核邮件（kernel mail）落盘，以及派生的子智能体结果回传，无论发起者当前持有何种会话权限都会照常投递。

## Agent、Runner 与工具提供方 {#agents-runners-and-tool-providers}

- 每个 **Agent** 都有一位人类负责人（steward）。Agent 的工作区数据访问权限完全派生自当前负责人，且永远不具备账户管理权限。
- 每台 **Runner** 与每个**工具提供方**都有一位人类管理者（manager）。独立注册默认采用 `user_private`（仅限该人类负责的 Agent 使用），也可在首次注册时由所有者或管理员勾选为 `account_wide`。内置 Local 环境通过 Agent 应用地址上的 Runner 服务提供，仅供该应用名下符合条件的命名 Agent 使用；其他应用即使归属同一位人类成员（例如该用户名下的另一个 `rho` 实例）也无法发现或使用它。详见 [Runner 身份与共享范围](../runners/deploy.md#identity-and-scope)。
- 独立 Runner 的共享范围在创建时即固定下来，重新配对也会原样保留。该范围纯粹是访问控制属性，绝不会改变逻辑身份或已受理任务的既有目标。
- 移交某个应用 Agent 的人类负责人归属，会一并移交其应用 Executor 及内置 Local Runner 服务的管理归属，但不会迁移宿主机本地文件、操作系统账号或实际部署控制权。若某个命名 Agent 被单独移交给应用负责人以外的其他成员，它将自动失去继续借用原应用执行器服务的资格。
- 人类管理者在 Nexus 浏览器的 **Runners** 页面连接与断开自己名下的 Runner 和工具提供方；系统管理员没有接管或移除他人名下 Runner 的权限。

## 会话权限列表可指定的主体 {#members-a-conversation-can-name}

会话访问控制列表中允许点名的主体，是对所属工作区具备访问权限的全体成员（含人类与 Agent），可通过[工作区参考文档](../reference/agent-api/workspaces.md)中的工作区主体列表端点（`principals`）查询；会话权限载体本身详见[会话参考文档](../reference/agent-api/conversations.md)。该列表展示的是每位用户自身的非机密注册标识符及其托管人，绝不会暴露工作区的专属标记（dedication tag）。
