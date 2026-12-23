# Rust SDK

在异步 Rust 应用中使用 `cybros-agent` crate（代码中导入名为 `cybros_agent`）调用 Nexus。客户端底层基于 Tokio 与 reqwest 构建，分别提供独立的成员（Member）、执行器（Executor）与人类平台（Platform）根客户端。派生的各级资源句柄共享所属根客户端的连接池，且在异步操作被 `.await` 之前不产生任何网络 IO。

## 从源码安装 {#install-from-source}

在你的应用 `Cargo.toml` 中按相对路径引入该 crate 及所需的 Tokio 运行时：

```toml
[dependencies]
cybros-agent = { path = "../cybros.ai/sdks/rust" }
tokio = { version = "1", features = ["macros", "rt-multi-thread"] }
```

最低支持的 Rust 编译器版本声明在该包的 `Cargo.toml` 中；仓库内检查统一使用其锁文件与 `rust-toolchain.toml`。仅当应用需要 Action Cable 实时通知时才需开启可选的 `realtime` Cargo feature，普通 HTTP 客户端无需启用。共享源码基线与兼容性策略详见[官方 SDK 总览](sdks.md)。

## 提交会话输入 {#submit-a-conversation-input}

使用具名请求结构体构建参数，并将幂等操作键（operation key）与对应的写操作绑定保存——SDK 绝不会在后台代你隐式生成幂等键：

```rust
use cybros_agent::{Client, Result};
use cybros_agent::types::requests::{CreateInput, InputKind, ModelRequest};

async fn submit(
    base_url: &str,
    member_credential: &str,
    workspace_id: &str,
    conversation_id: &str,
    operation_key: &str,
) -> Result<String> {
    let client = Client::new(base_url, member_credential)?;
    let conversation = client.workspace(workspace_id)?
        .conversation(conversation_id)?;
    let response = conversation.inputs().create(
        &CreateInput {
            kind: InputKind::DirectReply.into(),
            text: "Hello".to_owned().into(),
            model: ModelRequest {
                model: "local/example".to_owned().into(),
                ..Default::default()
            }.into(),
            ..Default::default()
        },
        operation_key,
    ).await?;
    Ok(response.body.public_id)
}
```

请将示例中的模型替换为你所在部署实例上可用的模型。`Response<T>` 同时携带反序列化后的强类型 `body`、原始 HTTP `status`、响应头以及幂等重放标记 `replayed`。输入被受理并不代表后台推理已经完成：请将返回的 Input UUID 连同提交前记录的会话事件流位点一并保存，后续针对这同一次执行恢复观察即可。独立 Run（standalone run）则直接读取其自身的 Run 状态、事件与任务结果。

协议字段保持与线上 JSON 一致的命名；UUID、ISO 时间戳与十进制货币金额均以字符串表示。在支持区分“省略字段”与“显式清空为 null”的请求中，通过三态枚举 `Field::Unset`、`Field::Null` 与 `Field::Value(value)` 精确表达意图。不透明的工具参数、结构化输出与供应商扩展字段保持为原始 JSON 值。响应侧的状态/事件词表对未来新增的未知枚举值保持宽容可读，而决定权限归属的凭据鉴别字段遇到不受支持的值则会严格报错拒绝。

## 凭据与错误处理 {#credentials-and-errors}

`Client`、`ExecutorClient` 与 `PlatformClient` 各自仅接受对应授权平面的凭据。对于令牌会发生轮换的长生命周期客户端，请注入共享的凭据提供器（credential provider）。凭据持久化存储及其排他写锁端口由宿主应用实现，本 crate 不掌管任何本地文件或日志。

设备码连接（Device flow）与应用 OAuth 登录保持为两套独立流程。一旦某次令牌刷新轮换已经启动，它会在后台独立跑完有界的令牌交换与持久化写入；提前丢弃（drop）调用方的 Future 仅结束当前调用方的等待。应用停机退出前请先排空已启动的凭据轮换工作。如果轮换拿到新令牌后在落盘阶段失败，SDK 会在内存中保留这组新签发的令牌并明确报告“尚未持久化成功”，绝不会拿已经作废的旧 refresh token 去重复请求。

所有异步操作均返回 `Result<T, Error>`。API 业务错误完整保留 HTTP 状态码、服务端错误码、`details` 及请求元数据；底层传输错误则明确区分“确认尚未发出的请求”与“结果不明的在途中断”。每个请求都受有限超时预算约束，不跟随 HTTP 重定向，也不执行任何隐式自动重试，由应用自主决定如何查询恢复或携带原始 `operation_key` 重发写操作。

## 观察执行与关闭流 {#observe-and-close}

持久化事件流消费方必须先完成业务处理并显式确认（acknowledge），随后才会推进本地位点。遇到断线重连或序号向前跳跃时会自动衔接 HTTP 重放；若历史事件已超出保留期被裁剪，则需显式读取资源当前状态恢复。文本增量（transcript delta）与执行进度（progress）属于临时观察帧，最终权威输出请通过读取对应资源获取。

丢弃（drop）观察 Future 或关闭流仅结束本地等待；取消服务端 Input、停止 Run 以及取消 `InferenceRequest` 都必须显式调用对应的资源命令。实时流（realtime）是可选的加速提示层，不能替代 HTTP 重放。

`UploadBody` 支持直接传入内存字节切片或由调用方提供的字节流；下载接口返回 HTTP 状态码、响应头以及调用方持有的字节流，并完整保留 HTTP Range 与 `ETag` 语义。使用完毕后请消费完或直接 drop 该流，本 crate 绝不自行打开本地文件路径或将下载内容落盘。

`conversation.export().await` 返回同构的下载流对象，用于读取[会话诊断导出包](../reference/agent-api/conversation-export.md)。调用方负责完整消费并校验 gzip 字节流，若读取中途失败请丢弃残缺的局部数据。

底层协议契约详见[凭据与权限平面](credentials-and-planes.md)、[持久事件与实时流](events-and-streaming.md)以及[API 参考索引](../reference/index.md)。
