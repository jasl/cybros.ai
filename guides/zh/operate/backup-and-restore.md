# 备份与恢复

组合套件安装实例的所有持久化数据都集中在其安装目录内：

```text
cybros/
  .env
  secrets.env
  compose.yaml
  deployment.compose.yaml   受管应用镜像与 Socket 覆盖编排
  updater.compose.yaml      独立的升级管理器编排项目
  images.env                激活后锁定的不可变镜像摘要引用
  cybros
  data/
    postgres/        PostgreSQL 数据库物理文件
    nexus/storage/   上传文件及其他持久化存储
    rho/home/        OAuth 凭据、设置、日志与实例身份
    rho/work/        内置 Runner 默认的 /home/runner 工作目录
    updater/         升级回执与进度日志
    updater-ipc/     仅与 Nexus 共享的私密 Unix Socket
```

从该目录外部额外绑定挂载进来的宿主机项目不包含在套件备份范围内。

## 执行完整备份 {#take-a-backup}

请先等待任何已受理的升级流程彻底结束，随后停止套件并执行快照。内置备份命令直接复用本地已缓存的 `updater` 镜像完成打包，宿主机无需安装 Ruby、`sudo` 或 `tar`：

```sh
cd "$HOME/.local/share/cybros"
./cybros stop
./cybros backup        # 输出 {id, created_at, size_bytes, path}
./cybros backups       # 列出全量安装快照与数据库导出清单
./cybros up
```

全量快照保存在 `backups/installations/<backup UUID>/installation/` 下，完整囊括 `.env`、`secrets.env`、Compose 与管理脚本、PostgreSQL 数据文件、已上传文件字节、`rho` 主目录与工作目录以及升级器回执，并原样保留文件属主与权限位。镜像版本同时锁定为备份时刻精确的 Nexus、`rho`、PostgreSQL 与 `updater` 镜像。备份根目录权限为 `0700` 且内含加密主密钥——请务必以私密方式将完整快照异地拷贝至另一块磁盘妥善保管。

备份会自动排除 Docker 镜像层本身、指向安装目录外部的符号链接目标，以及外部自定义绑定挂载。`.env` 中的 `CYBROS_BACKUP_KEEP`（默认为 `3`）分别独立保留最近完成的若干份全量安装快照与最近若干份迁移前数据库导出；任何失败的备份尝试都绝不会误删已有的完好备份。

直接拷贝正在运行中的 PostgreSQL 数据目录属于无效备份，切勿采用。

## 演练与恢复 {#restore}

建议在同一台宿主机上定期演练恢复流程：保持原实例处于停止状态，将列出的某份备份恢复到一个全新的空目录中：

```sh
./cybros stop
mkdir -m 700 "$HOME/cybros-restore-drill"
./cybros restore BACKUP_ID "$HOME/cybros-restore-drill"
# 仍在原安装目录下执行：清理已停止的容器与网络。
# 绑定挂载在原目录的数据全部保留，切勿添加删除卷的参数。
./cybros compose down
./cybros manager down
cd "$HOME/cybros-restore-drill"
./cybros up
./cybros status
```

`restore` 命令只负责解包还原，不会自动启动恢复出来的副本。之所以要先清理原实例已停止的容器，是因为在你修改项目名之前两份目录共用同一个默认 Compose 项目名。启动演练副本后，请在浏览器中验证能够正常登录、读取历史会话并查看已保存的设置；若需验证模型推理，请再发起一条真实对话——仅凭文件拷贝成功和 HTTP 健康检查绿灯，并不能证明供应商加密凭据可正常解密或模型调用可用。在确认恢复演练完全成功前，请一直保留原目录不动。

如果此前某次数据库迁移失败，`./cybros stop` 会拒绝在故障未决状态下直接停机：此时请先检查升级回执与保留下来的迁移容器日志，显式执行 `./cybros compose stop` 与 `./cybros manager stop`，再将更早一份匹配的完好快照恢复到全新的空目录中。切勿用旧版应用镜像强行启动可能已经跑过部分迁移的数据库。

## 跨机器与跨架构迁移 {#moving-between-machines-and-architectures}

迁移到另一台同架构机器时，只需在目标机安装好 Docker，保留属主与权限位完整拷贝已完成的全量快照，确保快照锁定的镜像在目标机可用，然后直接进入拷贝后的 `installation/` 目录启动即可。若目标机器的 CPU 架构不同（例如从 `amd64` 迁往 `arm64`）或 PostgreSQL 大版本不同，数据库部分请改用逻辑导出与导入，而不要直接跨架构拷贝物理数据目录：

```sh
./cybros compose exec -T db pg_dumpall -U postgres > nexus-databases.sql
```

单独导出的 SQL 文件既不包含已上传附件的二进制字节，也不包含 `rho` 本地凭据，不能替代整套系统的时间点全量备份。

## 迁移前自动数据库导出 {#automatic-pre-migration-exports}

受管升级流程会在应用停机之后、执行数据库迁移之前，自动将逻辑备份写入 `backups/databases/<operation UUID>.sql`（文件权限 `0600`）；一旦导出失败，迁移会被立即阻断。从浏览器发起的单组件升级仅执行这一步数据库备份；而在宿主机执行 `./cybros update` 默认创建的全量快照则会同时保留上传文件、`rho` 状态与全部配置文件。

## 密钥保护 {#secrets}

`secrets.env` 中保存着彼此独立的数据库密码、Rails 密钥以及 Active Record 字段加密主密钥。一旦遗失该文件，只能从历史备份中找回；严禁针对已有数据库重新生成一套新的加密密钥（否则密文列将永久无法解密）。当检测到数据目录已存在时，安装器也会拒绝凭空生成新密钥覆盖。
