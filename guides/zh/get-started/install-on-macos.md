# 在 macOS 上搭建 Nexus 开发环境

本指南介绍如何在 macOS 上从源码运行 Nexus 并参与其 Rails 应用开发，涵盖本地依赖安装、加密密钥生成、数据库初始化与测试运行。如果你只想直接运行并使用 Nexus 与 rho，而无需搭建源码开发环境，请参阅[安装默认套件](install.md)。

## 安装基础工具 {#install-the-tools}

如有需要，先运行 `xcode-select --install` 安装 Apple 命令行开发者工具，然后安装 [Homebrew](https://brew.sh/)。打开一个新终端执行：

```sh
brew install git rbenv ruby-build postgresql@18 vips pkgconf
```

按照官方文档安装 [Bun](https://bun.sh/docs/installation) 用于前端静态资源构建。Nexus 的 JavaScript 与 CSS 构建不需要安装 Node.js。

以下示例基于 macOS 默认的 `zsh`。将下面两行追加到 `~/.zshrc`，然后重新打开一个终端窗口：

```sh
export PATH="$(brew --prefix postgresql@18)/bin:$PATH"
eval "$(rbenv init - zsh)"
```

[rbenv](https://github.com/rbenv/rbenv) 会根据代码仓库根目录下的 `.ruby-version` 自动切换对应的 Ruby 版本。请勿使用 macOS 系统自带的 Ruby。

## 检出代码仓库 {#check-out-the-repository}

```sh
git clone https://github.com/jasl/cybros.ai.git
cd cybros.ai/nexus
rbenv install -s "$(cat .ruby-version)"
gem install bundler
ruby --version
bun --version
git --version
```

后续所有 Nexus 命令均在此 `nexus` 目录下执行。安装依赖时请严格保持锁定的 gem 版本；切勿将 `bundle update` 当作初始化步骤执行。

## 启动 PostgreSQL {#start-postgresql}

针对全新的本地数据库集群执行：

```sh
brew services start postgresql@18
pg_isready
psql -d postgres -c 'SHOW server_version;'
```

[Homebrew PostgreSQL 18](https://formulae.brew.sh/formula/postgresql@18) 会在安装时自动创建本地数据库集群，默认使用你当前的 macOS 用户名通过 Unix 套接字免密连接。请确保所使用的数据库角色具备创建数据库的权限（并行测试还会额外创建多个测试分片数据库）。

如果本机 `5432` 端口已被另一个 PostgreSQL 服务占用，请先切换到目标服务再继续。请务必通过 `psql` 查询服务端实际版本——单凭客户端命令版本号无法确认当前正在运行的服务端版本。

Nexus 同时也支持安装了 `pg_uuidv7` 扩展的 PostgreSQL 17（需针对该服务端自身的 `pg_config` 编译安装该扩展，数据库迁移与 Schema 加载会在主库中自动启用它）。PostgreSQL 18 已原生支持 UUIDv7，无需额外扩展。

## 配置本地密钥 {#configure-local-secrets}

Rails 支持加密凭据文件，而本地开发与测试流程默认使用由 `dotenv` 自动加载的私有 `nexus/.env` 文件：

```sh
test -e .env || install -m 600 env.sample .env
```

首次生成模板后，运行一次下方脚本以填充其中四项处于注释状态的密钥字段。已生效的非空值会被原样保留，重复运行不会轮换已有密钥：

```sh
ruby -rsecurerandom <<'RUBY'
path = ".env"
text = File.read(path)
keys = %w[SECRET_KEY_BASE ACTIVE_RECORD_ENCRYPTION__PRIMARY_KEY
  ACTIVE_RECORD_ENCRYPTION__DETERMINISTIC_KEY
  ACTIVE_RECORD_ENCRYPTION__KEY_DERIVATION_SALT]
keys.each do |key|
  next if text.match?(/^#{key}=.+$/)
  pattern = /^# ?#{key}=[ \t]*$/
  abort "Expected a blank template field for #{key}" unless text.match?(pattern)
  text.sub!(pattern, "#{key}=#{SecureRandom.hex(key == 'SECRET_KEY_BASE' ? 64 : 32)}")
end
File.write(path, text)
File.chmod(0600, path)
RUBY
```

请确保 `.env` 始终不被 Git 跟踪，并在重启之间保留这些密钥值——一旦更改加密密钥，此前已加密入库的模型供应商凭据将无法解密读取。运行默认测试套件不需要配置真实的模型供应商 API Key（测试全程使用模拟传输桩）。

使用 Homebrew 默认本地连接时，保持模板中的数据库连接字段处于注释状态即可。若连接其他本地 PostgreSQL 实例，请按需设置 `PGHOST`、`PGPORT`、`PGUSER` 与 `PGPASSWORD`。模板中的 `POSTGRES_PASSWORD` 仅用于 Docker Compose 内置数据库容器，不会影响本地直接运行的 Rails 连接。

测试数据库名称可通过 `RAILS_TEST_APP_DB_NAME` 与 `RAILS_TEST_CABLE_DB_NAME` 覆盖。请务必将测试库与开发库、生产库严格分开——测试初始化过程会直接清空并替换库内数据。日常本机 `localhost` 开发时，请保持生产环境域名来源（Origin）与 SSL 相关配置处于注释状态。

## 初始化并运行测试 {#prepare-and-test-nexus}

```sh
bin/setup
bin/download-tokenizers --check
bin/rails test
```

`bin/setup` 会安装 Ruby gem 与 Bun 依赖包、下载锁定版本的分词器（tokenizer）资源、在缺失时生成 Rails 凭据文件并初始化数据库；它绝不会自动创建 `.env`。下载分词器资源在初始化阶段需要联网；运行时计算 Token 数量仅读取本地已安装文件，且不会下载任何大模型权重。

请串行执行各个 Rails 测试命令。测试内部的并行 Worker 由 Rails 自动管理；切勿针对同一组测试数据库同时启动第二个测试进程或数据库准备命令。若偶遇测试清理阶段的死锁，可附加 `PARALLEL_WORKERS=1` 重新运行对应测试。运行 `bin/ci` 可执行包含系统测试在内的完整本地流水线（系统测试还需额外安装浏览器环境）。

## 启动开发服务 {#start-development}

```sh
bin/dev
```

在浏览器打开 `http://localhost:3000/setup` 创建首个所有者（Human owner）账号。`bin/dev` 会一并启动 Rails Web 服务、后台队列 Worker、模型执行器（model runner）以及前端资源监听进程。当你需要发起真实模型调用时，请前往[模型与供应商配置](../operate/models-and-providers.md)完成接入。

## 常见安装问题排查 {#troubleshoot-setup}

- **缺少 Active Record 加密凭据（Missing Active Record encryption credential）：** 检查 `nexus/.env` 中的三个 `ACTIVE_RECORD_ENCRYPTION__...` 字段是否均已取消注释且非空。仅配置 `SECRET_KEY_BASE` 并不能启用模型属性加密。
- **`token_counter_unavailable`：** 运行 `bin/download-tokenizers`，随后运行 `bin/download-tokenizers --check` 校验。替换分词器文件后请重启相关进程，因为已加载的分词器会缓存在进程内存中。
- **数据库连接被拒绝或角色不存在（Database connection refused or role missing）：** 检查 `pg_isready` 输出、当前激活的 PostgreSQL 服务版本以及环境变量中的 `PG*` 配置；请创建或切换到一个拥有建库（`CREATEDB`）权限的数据库角色。

## 下一步 {#next}

- [连接宿主机安装的 rho](connect-a-host-installation.md)：在本机安装 rho，将其连接到 `http://127.0.0.1:3000` 上的开发版 Nexus，选择模型并跑通对话。
- [构建你自己的 Agent](build-an-agent.md)：开发另一个接入 Nexus 的自定义智能体客户端。
- [Agent API 快速开始](../build/quickstart.md)：连接自定义 Agent 并发送第一条 API 请求。
- [Runner 快速开始](../runners/quickstart.md)：从本机向 Nexus 提供自定义工具服务。
