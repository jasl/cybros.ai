# OpenAPI 3.2 描述

Nexus 以 OpenAPI 3.2 JSON 格式公开其 HTTP API 描述文档。你可以下载该文档查阅请求与响应 Schema，或将其导入任意 OpenAPI 客户端工具。

## 路由 {#routes}

```http
GET /openapi.json
```

## 读取 OpenAPI 描述 {#read-the-description}

### 端点 {#endpoint}

`GET /openapi.json`

### 请求 {#request}

无需认证、查询参数或请求体。

### 响应 {#response}

`200 application/json` 返回包含 `openapi: "3.2.0"` 的 OpenAPI 文档。其中的相对 `servers` URL 指向当前实例，并自动包含已配置的部署路径前缀。

该文档覆盖 [Agent API](agent-api.md)（含执行器传输平面）、[Platform API](platform-api.md) 以及 [OAuth](oauth.md) 的机器端点。每个操作都显式声明其接受的凭据平面；读取描述文档本身不会授予调用这些接口的任何权限。

浏览器 HTML 页面与 WebSocket 消息格式在各自所属的参考页中说明。文件下载与流式接口在 HTTP 描述中声明其真实的媒体类型（media type）。

### 状态码 {#status-codes}

`200` 返回描述文档。若发生未捕获的服务端故障，可能返回非 JSON 响应。

## 维护描述文档 {#maintain-the-description}

OasRails 直接读取 Rails 路由表与控制器动作（action）旁的 YARD 注释声明。每个 HTTP API 动作均标注 `@oas_include`、摘要说明、资源标签以及显式的请求与响应声明。具体控制器类注释通过 `@auth` 声明凭据方案，公开免认证动作标注 `@no_auth`。共享 Concern 保有动作级 Schema 声明，而具体控制器负责提供其所属的凭据平面。

可复用的 Schema、参数、请求体与响应定义集中存放在 `nexus/config/openapi/components.json` 中，控制器动作通过引用指向它们：

```ruby
# @oas_include
# @summary Read a workspace
# @tags Member, Workspaces
# @parameter public_id(path) [!String] Public UUIDv7. format: (uuid)
# @response_ref (200) #/components/responses/AgentApiV1WorkspacesShow
def show
  # Render the existing resource projection.
end
```

当字段、必填约束、状态码或可接受凭据发生变化时，必须同步更新对应声明。Schema 描述的是公开响应投影（包含条件出现字段与可空字段），数据库底层列结构并不直接构成公开响应契约。由调用方自行编写的不透明 JSON 以及由工具提供方上报的 JSON Schema 保留其开放对象形态。

在 `nexus` 目录下运行以下命令执行校验：

```sh
bin/rails openapi:check
bin/rails test test/controllers/openapi_test.rb
```

`openapi:check` 会生成 `tmp/openapi.json` 并通过 Bun 调用 Redocly CLI 完成规范校验；请求测试使用 `json_schemer` 校验真实响应是否符合 Schema；路由覆盖率测试负责拦截遗漏的接口动作或路径参数。本参考手册与 SDK 契约夹具（fixtures）继续共同描述并验证运行时行为。

生产环境在每个工作进程内缓存生成的描述文档；开发环境在每次读取时动态重建，因此修改控制器声明或组件 Schema 后无需手动执行导出即可立即生效。生产环境仅依据已部署的源码与受控 Schema 生成文档，不读取任何账户业务数据，也不依赖测试支持代码。
