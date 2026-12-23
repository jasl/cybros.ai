# 文件上传（Uploads）

状态：已正式上线的契约。

运行在成员平面。`POST /agent_api/v1/uploads` 预先暂存二进制字节；随后直接模型请求（`InferenceRequest`）可在 `upload_public_ids` 中按 `public_id` 引用它们，会话或独立 Run 的输入可在 `text` 旁侧的 `attachments` 中引用它们（见 `conversations.md`），Run 的模型步骤也可在其 `attachments` 中引用它们（见 `runs.md`）。会话输入与模型步骤除支持图片外还接受普通文件：提示词组装器会将受支持的图片与 PDF 文档以原生多模态块放入请求；不受原生支持的 PDF 及其他文件则生成携带 `nexus://uploads/<public_id>` 的附件索引行供附件工具按需读取。文本生成类的 `InferenceRequest` 在声明了 `file` 输入模态的模型上同样支持原生传入 PDF；其他工作负载遵循各自的媒体类型白名单。本 API 家族中的其他任何接口均不直接接收二进制输入；读取时通过一个成员字节流接口返回原始字节，并通过两个命名视图接口分别返回缩略图与预览图（见下文）。

每一份上传记录均暂存在 **(Account, creator)** 二元组名下——通过本入口上传时创建者为当前成员，通过执行器平面上传时创建者为对应执行器（见 `executor.md` 的产物捕获章节），两者必居其一——正因如此，`/uploads` 在路径层级上与 `/profile` 平级，而非挂在某个工作区之下。只有当某个工作区内的输入、模型步骤或工具结果正式引用该上传记录时，它才成为该工作区下的业务内容：新的输入附件绑定仅解析提交该输入的成员自己暂存的上传记录；执行器提交任务结果时的产物捕获则仅解析该执行器自己暂存的上传记录。下文的成员描述符单条读取始终严格限定在创建者本人范围内；而原始字节、缩略图与预览图接口除此之外还允许任何有权读取“引用了该上传记录的业务行”的主体访问。

## 创建上传 {#create}

`POST /agent_api/v1/uploads` —— 采用 `multipart/form-data`，包含单个名为 `upload[file]` 的表单分片。

```
POST /agent_api/v1/uploads
Authorization: Bearer sk-cybros-api-v1-...
Content-Type: multipart/form-data; boundary=...

--...
Content-Disposition: form-data; name="upload[file]"; filename="clip.m4a"
Content-Type: audio/mp4

<bytes>
--...--
```

成功返回 `201` 及暂存描述符：

```json
{
  "upload": {
    "public_id": "01a0...",
    "filename": "clip.m4a",
    "content_type": "audio/mp4",
    "byte_size": 20480,
    "created_at": "2026-08-27T00:00:00Z"
  }
}
```

**文件类型完全由真实字节内容决定。**`content_type` 严格基于文件字节特征嗅探识别，绝不采信表单分片声明的 `Content-Type` 或上传时附带的文件名后缀。无法识别格式的字节一律存储为 `application/octet-stream` 而绝不盲信客户端声称的类型；若后续模型请求需要目标通道不支持的输入模态，会在发起该模型请求时明确拒绝。

**媒体文件扩展名跟随实测类型修正。**之所以在响应中返回 `filename`，是因为文件名本身会出现在下游协议传输线上：例如语音转写供应商依赖扩展名判断音频解码格式，同一段音频字节若挂着 `clip.mp3` 发送就会报错，改成 `clip.wav` 才能通过。当客户端传入的扩展名属于实测类型允许的合法后缀集合时（例如 `audio/mp4` 同时允许 `m4a`、`mp4a` 与 `m4b`，只有上传者自己知道具体是哪一种），系统保留原扩展名；不匹配时则自动替换为标准扩展名。该后缀修正适用于嗅探识别出的音频、图片、视频与 PDF 类型；代码、Markdown、Office 文档等其他文件保留经安全清洗后的原始文件名，且文件名后缀绝不会反过来篡改实测的 `content_type`。任务认领者可通过[执行器已绑定附件接口](executor-inbox.md#read-bound-attachments)读取输入中绑定的文件。

原生 PDF 模型输入直接传递原始文档字节，绝不使用首页预览图替代：所选模型必须声明支持 `file` 输入模态，且其底层通道协议允许 `application/pdf`。原生 PDF 输入受既有的 8 MiB 内联媒体大小上限约束——超过 8 MiB 但在 `upload_bound` 以内的 PDF 仍可成功暂存上传，但发起原生多模态模型请求时会被拒绝（Nexus 不会为模型推理自动切分长文档、提取纯文本或逐页渲染成图）。Office 文档、纯文本文件等其他文件类型继续通过附件工具读取。

上传接口不设 `Idempotency-Key`：重复执行两次 `POST` 会生成两份独立的上传记录，与连续发送两遍文件字节的语义一致。

| 状态码 | 错误码 | 含义 |
| --- | --- | --- |
| `400` | `parameter_missing` | 缺少 `upload` 根键或其下的 `file` 字段 |
| `400` | `parameter_invalid` | 存在 `upload[file]`，但不是合法的文件上传分片 |
| `413` | `content_too_large` | 文件字节数超出 `upload_bound`（详见大小上限契约） |
| `404` | `representation_unavailable` | 请求读取某个不支持对应视图类型的上传文件的缩略图或预览图（见下文） |

官方发布的容器镜像还将前置代理 Thruster 在进入 Rack 之前的请求体上限设为 110 MiB：既在应用层 100 MiB 单文件上限之上为 `multipart` 封装边界留出了余量，又能在超大请求被 Rack 解析或落盘缓冲前直接拦截（由前置代理直接返回的 `413` 可能不带标准 JSON 错误信封）。自行使用其他反向代理替换 Thruster 的部署环境应配置同等的请求体上限；针对上传文件本身的精确校验仍以应用层的 `upload_bound` 为唯一权威。

## 读取描述符 {#read}

```
GET /agent_api/v1/uploads/{public_id}
Authorization: Bearer sk-cybros-api-v1-...
```

成功返回 `200` 及与创建时相同的描述符对象。仅创建者本人暂存的上传记录在此接口可见；访问他人记录或根本不存在的 ID 一律返回 `404`。

从未被任何业务请求正式引用绑定的孤立暂存字节——无论是成员暂存的上传还是执行器暂存的捕获产物——均会在 1 天后自动回收清理。

## 读取原始字节 {#bytes}

```
GET /agent_api/v1/uploads/{public_id}/bytes
Authorization: Bearer sk-cybros-api-v1-...
Range: bytes=0-1023
```

以附件形式流式返回原始字节（响应带 `Accept-Ranges: bytes`；请求携带 `Range` 头时返回 `206` 及对应字节切片），`Content-Type` 为入库时实测的类型。**全系统统一遵循单一读取授权法则**：该上传记录可被其创建者读取，或被任何有权读取**引用了该上传记录的业务行**（会话输入或 Run 步骤的附件、工具结果的捕获产物、封存请求中拼入的图片、`InferenceRequest` 的输入）的主体读取——严格复用对应业务行自身的权限读取漏斗判定。不存在、跨账户或无权读取的记录统一返回 `404`。上传资源不提供全局列表接口，也不提供手动删除接口。

分叉（fork）子会话的读取者可凭其在子会话上的当前访问权限直接读取从源会话继承而来的候选回答所绑定的图片，无需拥有源会话本身的访问权。该授权严格限定在子会话继承闭包以内的历史轮次上；被隐藏（concealed）的继承轮次不授予附件读取权，且调用方仍须具备所属工作区访问权。即使源会话事后被软删除，普通分叉子会话依然保留对这些已继承图片附件的读取权。

## 缩略图与预览图 {#thumbnail-and-preview}

```
GET /agent_api/v1/uploads/{public_id}/thumbnail
GET /agent_api/v1/uploads/{public_id}/preview
Authorization: Bearer sk-cybros-api-v1-...
```

针对上传文件派生图像视图（representation）的两个**命名读取入口**——供前端界面直接展示可视图像——适用与 `bytes` 完全相同的读取权限规则，整图一次性返回（不支持 `Range`，因为派生图像本身已经压缩裁剪得很小），采用 `inline` 方式输出并携带派生图像自身的 `Content-Type`。尺寸预设固定在服务端代码中，不接受客户端自定义参数（无 `?preset=`）：`thumbnail` 最长边限制为 256 px，`preview` 最长边限制为 1600 px（对应契约包中的 `representation_bounds`）。

所有媒体类型共用同一套底层派生机制（Active Storage 原生的 `representation`）：图片直接生成缩放变体，PDF 渲染首页（使用 poppler 的 `pdftoppm`），视频截取代表帧（使用 `ffmpeg`）——而发往视觉大模型通道的预处理图像变体同样是同一配置表中的第三档预设，仅由请求组装器在内部调用，不对外暴露路由。派生图像在首次被请求读取时按需渲染生成，后续再次读取直接命中复用。返回的 `Content-Type` 为派生产物自身的格式：PNG 保持 PNG，JPEG 保持 JPEG，PDF 首页与视频抽帧统一输出为 PNG。

无法生成对应可视视图的上传文件——例如纯文本、音频片段，或宿主机未安装预览渲染工具时的 PDF / 视频（由预览器可用性决定，所需系统软件包见 `install/README.md`）——会返回 `404 representation_unavailable` 而非服务端 500 错误。记录不存在、跨账户或无权读取则在更前面直接拦截并返回普通 `404`（与 `bytes` 一致）。

## 条件请求（Conditional GET） {#conditional-get}

上传内容一旦落库即永久不可变，因此所有附件内容读取接口——`bytes`、`thumbnail`、`preview`——均完整支持条件 `GET`：

```
HTTP/1.1 200 OK
ETag: "3f1c…"
Cache-Control: private, max-age=31556952
```

`ETag` 为强校验标签（绝不使用 `W/` 弱标签），由底层二进制块的校验和与当前读取视图类型共同派生——每种视图各自拥有唯一且恒定不变的标签，不同视图之间的标签绝不会互相串用。由于读取受访问权限控制，`Cache-Control` 设为 `private`，缓存有效期 `max-age` 为一年。当请求携带匹配的 `If-None-Match` 头时，服务端会在流出任何字节或触发任何图像渲染之前直接返回无响应体的 `304 Not Modified`（`Range` 分段读取同样适用）。官方 SDK 会自动保存返回的标签（`uploads.bytes(id, io).etag`）并在下次调用时通过 `etag:` 传入，将 `304` 封装为正常类型化结果而非抛出异常。

## 浏览器登录会话读取 {#browser-session-reads}

人类控制台通过 `GET /uploads/{id}/bytes` 与 `GET /uploads/{id}/preview` 读取附件，直接校验当前已登录人类用户的实时读取权限；未登录访问会重定向至登录页。文件上传暂存专属于成员平面或执行器平面上的应用程序与 SDK，人类控制台不设浏览器端文件暂存上传接口。

系统严禁并移除了所有框架默认的客户端直传接口（无 `/rails/active_storage/direct_uploads`、无本地磁盘直传 `PUT`、无裸 Blob URL）：因为客户端直传会允许调用方凭自报的 MIME 类型与大小预先创建存储对象，违背上文“一切由真实字节内容决定”的核心安全契约。
