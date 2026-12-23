# TypeScript SDK

在 Node.js 应用中使用 `@cybros/agent` 调用 Nexus。该包提供强类型的异步资源客户端、OAuth 与设备码凭据仪式、执行观察器以及独立的可选实时流入口。产物同时包含 ESM JavaScript 代码与严格 TypeScript 类型声明，所有协议字段均保留原始的 `snake_case` 命名。

## 从源码构建与安装 {#install-from-source}

开发环境请使用 Node 22.13+ 或 Node 24，以及包内 `packageManager` 字段声明的 pnpm 版本。在仓库的 `sdks/typescript` 目录下执行构建：

```sh
pnpm install --frozen-lockfile
pnpm run build
```

在你的应用 `package.json` 中按检出目录的相对路径添加本地文件依赖，然后运行 `pnpm install`：

```json
{
  "type": "module",
  "dependencies": {
    "@cybros/agent": "file:../cybros.ai/sdks/typescript"
  }
}
```

受支持的运行时版本为 Node 22 与 Node 24。这是一个服务端 SDK；浏览器前端应用应调用其自有后端服务提供的接口，而非在浏览器中直接运行该包。共享源码基线与兼容性策略详见[官方 SDK 总览](sdks.md)。

[运行独立 SDK Agent](standalone-agent.md) 提供了一份包含设备码配对、本地应用工具服务、跨进程恢复与文件下载的完整可运行示例。

## 提交会话输入 {#submit-a-conversation-input}

传入成员凭据并使用分层作用域句柄发起调用。构造资源句柄不会发起任何网络请求。请将每次写操作的幂等键与业务意图绑定保存，以便需要显式重试时复用原键：

```ts
import { Client } from "@cybros/agent";

const client = new Client({
  baseURL: "https://nexus.example",
  credential: process.env.CYBROS_API_KEY!,
});
const { workspace } = await client.workspaces.create(
  { name: "SDK example" },
  { idempotencyKey: crypto.randomUUID() },
);
const { conversation } = await client.workspace(workspace.public_id)
  .conversations.create({}, { idempotencyKey: crypto.randomUUID() });
const chat = client.workspace(workspace.public_id)
  .conversation(conversation.public_id);
const position = { cursor: null, sequence: 0 }; // New Conversation.

const accepted = await chat.inputs.create(
  { kind: "direct_reply", text: "Hello", model: { model: "local/example" } },
  { idempotencyKey: crypto.randomUUID() },
);
const execution = chat.inputExecution(accepted.input.public_id, position);
await execution.refresh();
const snapshot = await execution.recover();
```

请将示例中的模型替换为你所在部署实例上可用的模型。刚被受理的 Input 可能仍在队列中等待物化，此时 `snapshot` 可能为 `null`；后续轮询刷新、超时控制与持久化存储由应用自行负责。若向已有会话提交输入，请在提交前先记录会话当时的事件流位点（position），并将该位点与受理返回的 Input UUID 一并保存。观察器会严格恢复该 Input 的原始执行及其自动回退链，绝不会将后续新输入或手动重新生成的候选回答误作本次答案。

创建操作的回执对象同时暴露资源实体、HTTP `status`、`replayed` 布尔标记与 `requestId`；常规读取直接返回强类型资源对象。序列化请求时值为 `undefined` 的字段会被省略，显式传入的 `null` 原样保留为 `null`，不透明 JSON 载荷的内部键名不做任何转换。

## 凭据与取消语义 {#credentials-and-cancellation}

Runner 或工具提供方请使用 `ExecutorClient`，人类个人设置与管理接口请使用 `PlatformClient`。`Sessions` 用于密码登录，`DeviceFlow` 与 `ApplicationOAuth` 分别实现设备码配对与应用登录授权仪式。各个客户端应当传入哪个平面的令牌详见[凭据与权限平面](credentials-and-planes.md)。

对于需要轮换刷新的凭据，请改传 `credentialProvider` 替代静态 `credential`，客户端会在每次发起请求时调用一次该函数。`OAuthCredentials` 读写应用注入的 `CredentialStore` 接口，而 `APIKeyCredentials` 持有对应平面的静态密钥；SDK 绝不自行决定文件保存路径，也不输出任何日志。

每次请求均可通过选项传入 `AbortSignal` 与有界的 `timeoutMs`。取消信号仅终止本地 HTTP 请求或本地观察等待，不会取消服务端已受理的 Input，也不会停止正在运行的 Run。已经开始执行的 OAuth 令牌轮换即使调用方提前放弃等待，仍会跑完有界的令牌交换与落盘流程；应用退出关闭前请先排空在途的凭据轮换任务。

`APIError` 及其子类完整暴露 HTTP 状态码、服务端错误 `code`、`details`、请求 ID 以及重试退避信息。客户端拒绝跟随重定向，也不会自动重试任何请求；写操作结果不明时，请先通过对应资源查询状态，或显式携带原始幂等键重发。

## 事件流与二进制数据 {#events-and-binary-data}

`chat.feed()` 用于重放持久化事件。`consume(handler)` 仅在回调函数成功执行完毕后才会推进消费位点；若改用异步迭代器（`for await`），则会在请求下一条事件时隐式确认上一条——因此中途提前跳出循环可能导致最后一条事件在下次重连时被重放一次。遇到因超出保留期产生的历史断层时，需要由应用显式读取当前资源状态完成恢复。

实时流模块位于独立的 `@cybros/agent/realtime` 子路径入口下，依赖可选的 `ws` peer dependency；仅使用 HTTP 的消费方完全不会加载该模块。WebSocket 仅提供低延迟唤醒提示，持久化事件流仍通过 HTTP 重放完成权威对齐。消费结束后请及时关闭订阅与事件流实例。

文件上传接收调用方持有的 `Blob` 数据；文件下载返回调用方持有的 `ReadableStream` 以及 HTTP 状态码、`ETag` 与分片范围（Range）元数据。读取完毕或不再需要时请完整消费或主动取消该流，SDK 绝不自行写入本地磁盘文件。

`chat.export(options)` 返回同构的调用方自有下载流，用于获取[会话诊断导出包](../reference/agent-api/conversation-export.md)。请完整读取校验 gzip 流；若读取中途失败，请直接丢弃已收到的局部字节。

底层协议规范详见[持久事件与实时流](events-and-streaming.md)、[收件箱认领与结果提交](../runners/claims-and-results.md)以及[API 参考索引](../reference/index.md)。
