# 部署拓扑

`rho` 作为前台守护服务连接至 Nexus 运行。你既可以通过组合 Docker 套件在同一台机器上一并部署 Nexus 与 `rho`，也可以将独立宿主机或容器中的 `rho` 连接到已有的 Nexus 实例。

| 部署拓扑 | 适用场景 | 工具实际运行位置 |
| --- | --- | --- |
| 组合 Docker 套件 | 个人服务器、家庭实验室（Home Lab）、支持 Docker Compose v2 的 Linux NAS，或同时运行 Nexus 与 `rho` 的团队虚拟机 | 默认在 `rho` 容器内部运行（所有持久化数据集中在同一 `data/` 目录下，便于 NAS 存储卷挂载） |
| [Dokploy](dokploy.md) 或 HTTPS 反向代理 | 需要自动签发 HTTPS 证书与域名路由的个人云 VPS 或团队服务器 | 默认在 `rho` 容器内部运行 |
| 宿主机直接安装 | 连接到家用服务器 / NAS 或云端 Nexus 的个人 Mac 或 Linux 工作站 | 以运行 `rho` 的宿主机系统用户身份运行 |
| `rho` 搭配独立执行器 | 在 NAS 或云 VPS 上保持 7×24 浏览器与 Telegram 在线，同时让代码与工作文件留在本地工作站或编译机上 | 在各工具声明绑定的目标 Runner 上运行（纯出站 HTTPS 连接，工作站无需开放任何入站端口） |
| 自定义独立 Runner | 供团队多应用共享的执行环境（`account_wide` 或 `user_private`） | 在该 Runner 所在的宿主机或容器上运行 |

Runner 直接使用其部署所在的操作系统环境，由宿主机、容器或虚拟机提供文件系统、依赖库与隔离边界。工作目录只是工具启动时的初始路径，而非文件系统访问沙箱。同一次运行可以协同调用多台 Runner；修改会话的默认 Runner 仅影响后续未显式指定目标的工具调用，绝不会自动拷贝或同步文件。

`rho` 内置的 Local Runner 仅供该实例自身的主智能体、Bot 与子智能体使用。跨多个应用共享环境需要使用独立 Runner，但官方目前没有单独分发的第一方独立 Runner 可执行程序。关于实现或部署独立执行器的规则，请参阅 [Runner 身份与共享范围](../runners/deploy.md#identity-and-scope)。

## 组合 Docker 套件 {#the-combined-stack}

具体安装步骤详见[安装默认套件](../get-started/install.md)。安装脚本会拉取 `docker.io/jasl123/cybros-nexus`、`jasl123/cybros-rho` 与 `jasl123/cybros-updater` 镜像，并在安装目录的 `data/` 下初始化绑定挂载目录。

在套件内部网络中，`rho` 通过 `http://nexus` 访问 Nexus，而面向浏览器的跳转链接则使用保存的公开 URL。默认端口为 Nexus `3300`、`rho` `7777`。

```sh
./cybros instructions
./cybros status
./cybros rho status
./cybros logs rho
```

### 局域网、家用服务器与 NAS 访问 {#lan-home-server-and-nas-access}

交互式安装向导中的家用服务器选项会询问浏览器可访问的局域网主机名或 IPv4 地址（例如 Mac mini、Linux 家用主机，或运行 Docker Compose v2 的 NAS）。在 NAS 上安装时建议传入 `--dir /path/on/volume/cybros`，使配置文件、PostgreSQL 与持久化状态全部保存在指定存储卷上。若需执行无人值守的局域网安装，可显式传入环境变量：

```sh
curl -fsSL https://raw.githubusercontent.com/jasl/cybros.ai/main/install/stack/install.sh | \
  CYBROS_BIND=0.0.0.0 \
  CYBROS_NEXUS_URL=http://home-server.local:3300 \
  CYBROS_RHO_URL=http://home-server.local:7777 \
  sh -s -- --yes
```

上述配置直接发布明文 HTTP 端口，不会配置域名、TLS 证书或反向代理，请仅在受信任的局域网内使用。若由运维人员自行前置 TLS 反向代理，请修改 `.env` 中的公开访问源（origin）与绑定地址，针对 HTTPS 公开地址将 `CYBROS_OAUTH_ALLOW_HTTP='false'`，并另行配置反向代理转发。Nexus 注册的 OAuth 回调地址严格固定为 `CYBROS_RHO_URL/auth/callback`，修改公开 `rho` 地址时必须同步更新。切勿将公开源设为容器内网名 `http://nexus`。

| 环境变量 | 默认值 | 用途 |
| --- | --- | --- |
| `CYBROS_INSTALL_DIR` | `~/.local/share/cybros` | 安装根目录；命令行 `--dir` 优先级更高 |
| `CYBROS_PROJECT_NAME` | `cybros` | Compose 项目名；同机部署第二套实例时请改用其他名称 |
| `CYBROS_BIND` | `127.0.0.1` | 两个服务端口在宿主机上的监听绑定地址 |
| `CYBROS_NEXUS_PORT` / `CYBROS_RHO_PORT` | `3300` / `7777` | 宿主机映射端口 |
| `CYBROS_NEXUS_URL` / `CYBROS_RHO_URL` | `http://localhost:3300` / `http://localhost:7777` | 浏览器可访问的完整 URL；其中 `rho` URL 同时也是精确匹配的 OAuth 回调源 |
| `CYBROS_OAUTH_ALLOW_HTTP` | HTTP 地址下默认为 `true` | 显式允许本机 / 局域网明文 HTTP OAuth 模式 |
| `CYBROS_IMAGE_TAG` | `latest` | `latest` 或形如 `yyMMddHHmm` 的 UTC 发布标签 |

编辑 `.env`（遵循 Compose dotenv 语法）后运行 `./cybros up` 即可应用变更。`secrets.env` 存放数据库密码、Rails 密钥与字段加密主密钥；只要仍需保留现有数据库，就绝对不要重新生成这些加密密钥。

### 挂载宿主机项目 {#host-projects}

若要让容器内的 `rho` 直接处理宿主机上已有的代码仓库，请编辑 `compose.yaml` 中挂载到 `/home/runner` 的源路径，并赋予容器内 UID 1000 写入权限。请注意，挂载自安装目录之外的外部项目不会包含在套件自带备份中。若目标文件位于另一台机器上，请在该机器上单独部署 Runner。

## Web 服务器容量 {#web-server-capacity}

生产环境下的 Nexus 采用“每个 Puma Worker 单请求线程”模型。默认 Worker 进程数取 `4` 与当前可用 CPU 核数中的较小值（向下取整，最少为 `1`）。可用 CPU 核数在服务器或容器内部实时检测并计入容器 CPU 配额限制：分配 2 核会启动 2 个 Worker，分配 8 核则启动 4 个 Worker。开发与测试环境保持单进程 3 线程。

| 环境变量 | 生产环境默认值 | 覆盖方式 |
| --- | --- | --- |
| `WEB_CONCURRENCY` | 不超过可用 CPU 核数，上限为 4 个 Worker | 显式指定 Worker 数量；设为 `0` 使用 Puma 单进程模式；设为 `auto` 使用全部可用 CPU 核数并解除 4 个 Worker 的上限 |
| `RAILS_MAX_THREADS` | 每个 Worker `1` 线程 | 每个 Worker 的并发请求线程数 |
| `RAILS_DB_POOL` | 每个进程每个数据库 `10`（若线程数更大则取线程数） | 显式指定连接池上限；独立的模型运行器（model runner）在该变量未设置时默认为 `16` |

请综合机器内存容量、实际工作负载与 CPU 核数规划 Worker 数量。每个 Worker 独立占用内存与数据库连接池，调大 Worker 数会相应推高潜在的 PostgreSQL 最大连接数；后台作业进程、模型运行器与 Action Cable 连接同样需要消耗数据库连接额度。连接池大小只是按需分配的上限，启动时不会预先占满全部连接。

在组合 Docker 套件中，将覆盖变量写入安装目录的 `.env` 后执行 `./cybros up` 即可重建相关服务；全新安装时也可直接将这些环境变量传给安装脚本，保持 `WEB_CONCURRENCY` 未设置即可在每次启动时按当前 CPU 自动计算。独立 Nexus Compose 部署请编辑 `.env.docker` 并运行 `docker compose --env-file .env.docker up -d`；裸机部署请在系统服务管理器中配置环境变量并重启 Nexus。

**Administration → System upgrade** 页面会展示当前 Web 进程的环境变量覆盖值与数据库连接池大小；修改这些参数需通过部署配置变更并重启进程生效。

## 宿主机部署 rho {#rho-on-a-host}

先使用宿主机安装器完成安装（详见[连接宿主机安装的 rho](../get-started/connect-a-host-installation.md)），然后执行：

```sh
rho setup --nexus-url https://nexus.example
rho server
```

`rho` 始终作为一个自带 Local 执行环境的完整应用运行。

守护进程自带浏览器静态资源服务，无需额外安装 Node、Deno 或 Bun。设置 `RHO_API_ONLY=1` 可关闭静态页面托管，仅保留控制 API。

### 设置文件与环境变量 {#settings-and-the-environment}

运行时配置由唯一权威文件 `<RHO_HOME>/settings.json` 管理，可通过浏览器设置页、`rho settings`、`rho extensions configure` 及各插件命令在线编辑。环境变量仅在 `settings.json` 中尚未包含对应字段时提供初始种子值；一旦文件中已保存配置（含显式保存的空值），始终以文件为准；而命令行启动参数则仅对当次启动最高优先覆盖。真正留在环境变量中的，只有进程在读取 `settings.json` 之前就必须知道的启动参数：

| 配置项 | 用途 |
| --- | --- |
| `RHO_HOME` | 存放设置、实例身份、连接凭据与日志；升级时必须保留，严禁在并发运行的多个实例之间共享 |
| `RHO_NEXUS_URL` | 当前主目录绑定的 Nexus API 地址；首次配对时写入 |
| `RHO_BIND`、`--port`、`RHO_API_ONLY`、`RHO_WEBUI_ROOT`、`RHO_PUBLIC_URL` | 监听方式以及注册的 OAuth 回调源 |
| `RHO_NEXUS_PUBLIC_URL` | 当用户浏览器访问的 Nexus 地址与 `RHO_NEXUS_URL` 不同时，指定面向浏览器的公开源 |
| `RHO_TOOLS_ROOT`、`RHO_WORKSPACE`、`RHO_DEFAULT_MODEL`、`RHO_WEBUI_ACCESS` | 为对应的持久化设置项提供初始种子值 |

### 远程访问 {#remote-access}

宿主机 `rho server` 默认仅监听本地回环地址（loopback）。对于私有局域网 IP 地址上的任意合法端口，Nexus 默认直接放行 `rho` 的 `/auth/callback` 回调，无需额外登记；若使用自定义域名或公网 HTTPS 源，则必须在 Nexus 的 `NEXUS_OAUTH_REDIRECT_URIS` 中显式配置精确的回调 URL（配置后将替换默认放行集合）。此外，每次将 `rho` 绑定到非回环地址启动时，都必须附带传输安全断言：当前端套有 TLS 反向代理或加密 VPN 时传入 `--expect-external-encryption`；当明确选择本机或受信任局域网明文 HTTP 时传入 `--unsafe-plaintext`。`rho` 自身不终止 TLS。

```sh
rho server --bind 0.0.0.0 --port 7777 --expect-external-encryption
```

扩大监听范围后，默认门禁会要求所有访问浏览器先完成 Nexus 登录。若浏览器所处网络不便走完整 OAuth 跳转，可在 **Settings › General › Opening this page** 中改设独立解锁密码（Unlock password）。

当你将访问门禁切换为 **Open** 或 **Unlock password** 时，执行修改操作的当前浏览器会话保持已登录状态，而此前在旧模式下解锁的其他浏览器必须按新规则重新验证；若切换为 **Nexus sign-in**，则包括当前浏览器在内的所有仅解锁会话都必须重新通过 Nexus 登录；修改解锁密码会使其他已解锁浏览器立即失效，仅保留执行修改的当前页面。早已通过 Nexus 登录的浏览器始终保留其人类会话与完整平台权限。

## 独立 rho 容器 {#a-separate-rho-container}

官方发布的 `rho` 镜像启动的是完整的 `rho` 应用。将项目目录挂载进去并确保镜像内的 UID 1000 具备写入权限：

```sh
docker run -d --name rho --restart unless-stopped --stop-timeout 30 \
  -e RHO_NEXUS_URL=https://nexus.example \
  -e RHO_DISPLAY_NAME="project assistant" \
  -v rho-home:/var/lib/rho \
  -v "$PWD:$PWD" -w "$PWD" -e RHO_TOOLS_ROOT="$PWD" \
  docker.io/jasl123/cybros-rho:latest

docker exec rho rho connect
docker exec rho rho status
```

按 `connect` 输出的提示在浏览器完成设备码授权。之后即可直接通过该应用运行对话，例如执行 `docker exec rho rho run 'Describe this project'`。该容器的内置 Local Runner 专属于当前容器应用，无法被其他 `rho` 实例跨应用选用。上面的示例命令未发布浏览器端口；你既可以纯 CLI 使用，也可以按上文说明显式映射端口并配置传输安全策略。

请为每一个容器实例分配独立的状态卷。镜像默认工作目录为 `/home/runner`，系统用户主目录为 `/home/rho`，持久化状态目录为 `/var/lib/rho`。在 Docker Desktop 环境下，可通过 `host.docker.internal` 访问宿主机上运行的 Nexus。

## 停止、更新与恢复 {#stop-update-and-recover}

请为容器预留 30 秒停止宽限期，以便 `rho` 清理其持有的子进程组。组合套件通过 `./cybros update` 升级；独立容器请拉取新镜像并挂载原有的状态卷与项目目录重建容器；宿主机安装实例可先执行 `rho update --dry-run` 预览，再运行 `rho update` 快进源码并重跑安装脚本，最后通过托管 `rho` 的系统服务管理器重启进程。

`rho status` 用于查看连接状态，`rho doctor --strict` 用于自检本地运行时与工具依赖。这两者都不会发起真实模型请求；升级或恢复后请通过一次真实对话确认模型推理链路正常。
