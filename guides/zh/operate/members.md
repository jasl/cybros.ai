# 用户管理

一套安装实例对应一个账户（Account）。用户（Users）即登录使用系统的人类成员，分为所有者（Owner）、管理员（Administrator）与普通成员（Member）。每个 Agent 都由一位人类成员担任管理者（托管人，steward）。管理员负责维护全局系统设置与人类成员准入权限，但不会查看或干预任何成员如何使用自己的 Agent、会话内容或个人凭据。

## 添加人类成员 {#add-a-human-member}

活跃的所有者或管理员可以邀请新成员加入。在混合登录模式（mixed login mode）下，也可以直接为新成员签发临时密码；启用了企业单点登录（SSO）的实例则可通过显式配置的身份提供方准入符合条件的用户，详见[企业单点登录](enterprise-sign-in.md)。

### 通过链接或邮件邀请 {#invite-by-link-or-email}

打开 **Administration → Invitations**（`/admin/invitations`），输入受邀人邮箱并选择 `member` 或 `administrator` 角色。受邀邮箱与角色一经创建即固定不可改；如需调整请先撤销旧邀请再重新创建。已被现有成员注册过的邮箱无法重复发送邀请。

展开收件人邮箱下方的**邀请操作**，即可复制邀请链接、重发或撤销邀请。

- 每份邀请有效期为 7 天；每个邮箱地址在同一时刻只存在一条邀请记录（包括已过期的记录）。
- 未配置外发邮件服务时，直接复制邀请链接并通过私密渠道发给对方即可。持有该链接即允许以预设的固定邮箱与角色加入账户，系统不会额外验证收件箱所有权。
- 已配置 SMTP 与后台作业进程时，创建邀请会自动请求发送邮件；点击 **Resend** 可将有效期重置延长 7 天（两次重发至少间隔 60 秒）。界面显示“Email requested”仅代表发送任务已入队，不代表邮件已送达对方收件箱。
- 撤销邀请会立即使该链接的所有副本失效。

受邀人打开加入页面后，可通过已启用的企业 SSO 提供方登录，或在混合模式下设置显示名称与本地密码完成注册。接受邀请会在同一事务内原子创建用户身份并核销该邀请。

### 使用临时密码创建 {#create-with-a-temporary-password}

打开 **Administration → Users → Add user**（`/admin/users/new`），填写邮箱、显示名称与角色并设置初始临时密码，随后通过私密渠道告知对方。该用户首次登录时必须修改为自己的新密码。

## 密码恢复 {#password-recovery}

本地密码恢复仅在混合登录模式下可用。邮件重置要求该成员原本就设本地密码；若成员遗失的是外部 SSO 身份，请改走 [SSO 成员重连流程](enterprise-sign-in.md#reconnect-a-member)。无论哪种密码恢复流程，都不会恢复已被暂停或移除的成员资格、不会变更角色，也不会跳过登录直接放行。

**邮件自助重置。** 成员访问 `/passwords/new` 提交邮箱，点击邮件中的链接进入 `/passwords/edit?token=…`（链接有效期 15 分钟）。成功重置密码后，该成员此前所有的浏览器会话、API 会话以及个人访问令牌（PAT）都会立即失效。邮件重置依赖已配置的外发邮件服务与正在运行的后台作业进程；提交页面始终返回统一提示，绝不泄露某个邮箱是否已注册。

**宿主机本地恢复命令**（适用于未配置邮件服务的部署环境，在宿主机上运行）：

```sh
# 组合 Docker 套件（在安装目录下执行）
./cybros compose exec nexus bin/rails 'member_recovery:status[member@example.com]'
./cybros compose exec nexus bin/rails 'member_recovery:mint[member@example.com]'

# 独立 Nexus Compose 部署（在 nexus/ 目录下执行）
docker compose --env-file .env.docker exec app bin/rails 'member_recovery:status[member@example.com]'
docker compose --env-file .env.docker exec app bin/rails 'member_recovery:mint[member@example.com]'

# 裸机生产环境部署（在 nexus/ 目录下执行）
RAILS_ENV=production bin/rails 'member_recovery:status[member@example.com]'
RAILS_ENV=production bin/rails 'member_recovery:mint[member@example.com]'
```

`status` 仅只读查看账号状态，不会生成恢复令牌。`mint` 会输出一条有效期 15 分钟的一次性恢复路径，同时立即封禁该成员现有的所有会话与访问令牌，并在密码重置完成前禁止旧密码登录。请通过私密渠道将该路径发给本人：仅在浏览器打开页面不会消耗令牌，提交新密码才会正式核销。再次执行 `mint` 会使前一次签发的链接立即作废；链接自然过期后账号仍保持封禁保护状态，需重新签发一条新链接完成恢复。

Agent 与执行器凭据拥有各自独立的生命周期，人类密码恢复操作不会关停它们。

## 角色权限与自助管理 {#roles-and-self-service}

- **所有者与管理员**：管理全局账户设置、成员邀请、成员暂停与移除、模型供应商、数据保留期、全局用量报表以及系统升级。
- **每位人类成员**：在 **Settings** 下管理个人资料（含浏览器界面显示语言：英文或简体中文）、邮箱与本地密码、个人访问令牌与 API 会话，以及自己托管的 Agent（steward）、自己管理的 Runner（manager）和自己拥有的工作区（owner）。
- 修改绑定邮箱需要验证当前密码或通过已绑定的外部身份提供方重认证，并会使尚未使用的密码重置链接失效。常规修改密码会使旧的登录会话与令牌全部失效，仅保持当前操作浏览器处于已登录状态。

## 暂停与移除 {#suspend-and-remove}

暂停（Suspend）某位人类成员会立即阻断其访问权限，其名下的私有工作区在恢复激活前变为不可访问状态。移除（Remove）某位人类成员前，必须先将其名下所有未删除的工作区转移给其他活跃成员或执行删除。一旦确认移除，系统会立即切断该成员的登录与数据访问，并关闭其名下所有受管 Agent 与 Runner 的新任务准入；已在运行中的工作由后台有界异步收敛任务在数据安全点平稳停止，而不会在响应瞬间假装底层进程已经终止。

针对单个具体 Agent，管理员可以重新指派其人类托管人，或执行移除与恢复。移除 Agent 会立即吊销其成员访问权与应用层凭据，并异步强制停止（force-stop）其关联工作；独立注册的 Runner 不受影响。恢复 Agent 不会复活已作废的旧凭据，需由应用重新配对连接。

## 管理后台中的用户与 Agent {#users-and-agents-in-administration}

**Administration → Users** 列出所有可登录的人类成员。支持按姓名或邮箱搜索、按状态筛选，点击 **Manage** 即可调整角色、暂停或恢复访问，或移除用户。当前所有者（Owner）可在另一位活跃管理员的详情页将账户所有权移交出去。

**Administration → Agents** 单独列出账户内的 Agent 身份。管理员可以在此修改某个 Agent 的人类管理者，或移除与恢复其访问资格；但具体连接设置与 API 密钥仍保留在当前管理者个人的 **Agents** 页面中，不对管理员开放。
