# 使用 Dokploy 部署

你可以使用 Dokploy 在单台服务器上同时运行 Nexus、PostgreSQL 与完整的 `rho`。由 Dokploy 统一接管容器编排、HTTPS 路由转发与镜像更新。应用镜像已内置所需的全部语言运行时，宿主机无需安装 Ruby 或 JavaScript。

## 创建服务 {#create-the-service}

1. 在 Dokploy 项目中，于目标部署服务器上新建一个 **Compose** 服务，类型选择 **Docker Compose**（不要选 Docker Stack）。
2. 数据源选择 **Raw**，粘贴[官方 Dokploy Compose 配置](https://github.com/jasl/cybros.ai/blob/main/install/dokploy/compose.yaml)。
3. 打开 **Environment** 标签页，拷入[环境变量模板](https://github.com/jasl/cybros.ai/blob/main/install/dokploy/.env.example)，并配置两个浏览器可访问的 HTTPS 源地址（末尾不带斜杠）：

   ```dotenv
   CYBROS_NEXUS_URL=https://nexus.example.com
   CYBROS_RHO_URL=https://rho.example.com
   ```

4. 使用 `openssl rand -hex 32` 为每一个空白密钥字段分别生成独立随机值，将数据库密码、Rails 密钥以及三把加密密钥保存在 **Environment** 中。请妥善离线备份这些密钥，并始终与对应的数据卷成套保管。
5. 将 `NEXUS_SETUP_SECRET` 留空即可直接开放首次管理员初始化——第一个打开页面完成初始化的人将创建管理员账户。若希望限制这一步，可用 `openssl rand -hex 32` 额外生成一串密钥保存为 **Environment** 中的 `NEXUS_SETUP_SECRET`；创建首个所有者时从该面板复制填入即可（`rho` 绝不会接收或展示该密钥）。
6. 将 `CYBROS_IMAGE_TAG` 设为已发布的 UTC 版本标签（格式为 `yyMMddHHmm`），首次安装也可先使用 `latest`，随后保存环境变量。

这套编排包含数据库、存储卷初始化、数据库迁移、Nexus Web、后台作业、模型运行器（model runner）以及 `rho`。存储初始化与数据库迁移容器在执行完毕后会以成功状态自动退出，其余五个常驻服务保持运行。

## 配置 HTTPS {#configure-https}

将你拥有的两个域名解析指向该服务器。Dokploy 自动生成的 `sslip.io` 域名仅支持 HTTP，无法满足本方案的 HTTPS 要求。在 Compose 服务的 **Domains** 标签页中添加以下两条路由：

| 域名 | 服务名 | 容器端口 | 路径 |
| --- | --- | --- | --- |
| `CYBROS_NEXUS_URL` 中的主机名 | `nexus` | `80` | `/` |
| `CYBROS_RHO_URL` 中的主机名 | `rho` | `7777` | `/` |

为两条路由均开启 HTTPS 并选择相应的证书签发机构。TLS 在 Dokploy 的 Traefik 反向代理层终止，转发至上游容器的内部协议为 HTTP；宿主机不会直接向公网暴露任何应用或数据库端口。

如果在首次部署前服务下拉框为空，请选择 **Manual** 并手动填入上表中的服务名称。

点击 **Preview Compose** 核对域名路由与网络配置，随后点击部署。Nexus、`rho` 及其他后台服务通过共享的 Compose 内部网络互通：`rho` 在容器网内通过 `http://nexus` 请求 Nexus，而浏览器端授权跳转则使用公开的 Nexus HTTPS 源地址以及精确匹配的 `rho` `/auth/callback` URL。

等待部署完成后，使用你自己的域名依次检查 `https://nexus.example.com/up` 与 `https://rho.example.com/healthz`，确认无误后打开 `rho`。HTTP 健康检查仅确认服务可达，并不会自动配置模型供应商或验证模型推理。

## 配置 Cloudflare 缓存规则 {#configure-cloudflare-caching}

如果 `rho` 域名开启了 Cloudflare 代理（橙色云朵），请在首次打开 WebUI 前先配置好缓存规则。`rho` 在固定路径上返回 HTML、JavaScript 模块与 CSS，并附带 `Cache-Control: no-cache` 响应头，从而保证升级后浏览器每次都会协商校验最新版本。若 Cloudflare 开启了例如 4 小时的 Browser TTL 强制覆盖，该响应头会被改写，导致部署升级成功后用户浏览器仍在执行旧版前端脚本。

进入 Cloudflare 对应域名的控制台，打开 **Caching → Cache Rules**，新建一条名为 **rho: revalidate unversioned frontend** 的规则：

1. 选择 **Custom filter expression** 并填入以下表达式（将其中的 `rho.example.com` 替换为你自己的 `CYBROS_RHO_URL` 主机名）：

   ```text
   (http.host eq "rho.example.com" and not starts_with(http.request.uri.path, "/assets/"))
   ```

2. 将 **Cache eligibility** 设为 **Bypass cache**。
3. 添加 **Browser TTL** 并选择 **Respect origin TTL**（仅绕过边缘节点缓存并不会修正浏览器本地缓存策略）。
4. 部署该规则并确认状态为 **Active**，同时确认没有其他优先级更高的匹配规则覆盖上述设置。

请将该规则严格限定在 `rho` 的主机名下。排除 `/assets/` 前缀是为了保留 `rho` 对带内容指纹静态资源的长期不可变缓存；普通模块、样式表与扩展插件模块切勿以无版本号文件名放入 `/assets/` 目录。其他任何将 `rho` 置于 Cloudflare 之后的部署拓扑同样需要配置此规则。

部署规则后，使用你自己的域名穿过 Cloudflare 检查响应头：

```sh
curl -fsS -D - -o /dev/null https://rho.example.com/
curl -fsS -D - -o /dev/null https://rho.example.com/app.js
curl -fsS -D - -o /dev/null https://rho.example.com/styles/base.css
```

每个响应都应成功返回并保留 `Cache-Control: no-cache`，不得出现正数的 `max-age` 覆盖；命中该规则时预期返回 `CF-Cache-Status: DYNAMIC`。每次版本升级后都可复查上述响应头，并在浏览器中用普通刷新验证页面。仅靠健康检查端点无法发现前端静态文件缓存过期问题。

修改缓存规则或清理 Cloudflare 边缘缓存，无法主动失效此前已按旧 TTL 缓存在用户浏览器本地的副本；受影响的存量浏览器可能需要执行一次强制跳过缓存刷新（硬刷新），或等待旧 TTL 自然过期。一旦浏览器拿到修正后的响应头，后续升级只需普通刷新即可生效。

## 创建首个管理员并连接 rho {#create-the-owner-and-connect-rho}

在 `rho` 页面点击 **Connect to Nexus**。当数据库中尚无任何 Account 时，Nexus 会进入首次初始化引导。创建首个所有者（Owner）账号并批准 `rho` 的连接请求（仅当你事先配置了 `NEXUS_SETUP_SECRET` 时才需输入安装密钥）。授权完成后浏览器跳回 `rho`，并按标准连接流程自动绑定内置 Runner。

一旦首个 Account 创建完成，初始化入口即永久关闭，无法再创建第二个 Owner。若他人抢先完成了未加锁新实例的初始化，普通重新部署会原样保留数据库及该账号；若需推倒重来，必须销毁该实例关联的数据卷并重新初始化（其中已存的所有数据也会一并清空）。

接着在设置中配置模型供应商与模型，并发起一次真实对话验证推理正常。供应商密钥归属当前这套 Nexus 实例，部署过程不会从其他实例自动导入任何凭据。

## 数据持久化与版本升级 {#preserve-data-and-update}

该 Compose 服务管理四个命名数据卷（named volumes）：

| 数据卷名 | 存储内容 |
| --- | --- |
| `postgres-data` | Nexus PostgreSQL 数据库文件 |
| `nexus-storage` | 上传的附件与产物文件 |
| `rho-home` | `rho` 实例身份、设置、连接凭据与运行时状态 |
| `rho-work` | 供内置 Runner 使用的工作目录文件 |

在同一个 Compose 服务上执行重新部署会自动保留这些命名卷；新建另一个服务或项目则会生成不同的卷名。删除数据卷会彻底清空对应数据。备份或迁移实例时，请务必将 **Environment** 中的全部密钥与这四个数据卷一并完整保存。

升级前请先暂停新工作并完成一致性备份，随后将 `CYBROS_IMAGE_TAG` 修改为目标发布标签并重新部署。迁移容器会在 Nexus Web 及其工作进程启动前先行完成数据库迁移。部署过程中请关注容器日志，并在结束后再次核对两个健康检查端点。

此部署拓扑不运行独立套件的升级管理器容器，因此请统一通过 Dokploy 更新镜像，应用界面内置的自升级按钮在此模式下不可用。切勿在 Dokploy 托管的服务目录上直接混跑独立套件安装脚本。

关于命名卷备份与重新部署流程，可参阅 [Dokploy 官方 Compose 文档](https://docs.dokploy.com/docs/core/docker-compose)。请选择能保证数据库状态、上传文件、`rho` 状态与工作区文件彼此一致的备份方式——直接拷贝正在运行中的数据库卷目录并非有效的数据库备份手段。

## 下一步 {#next}

- [模型与供应商配置](models-and-providers.md)
- [部署拓扑](deployment-layouts.md)
