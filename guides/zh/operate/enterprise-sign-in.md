# 企业单点登录（SSO）

活跃的所有者或管理员可在 **Administration → Authentication** 下配置基于 OIDC 与 OAuth 2.0 的单点登录（SSO）身份提供方（例如 GitLab、Google Workspace、Microsoft Entra ID、Okta、Keycloak 或 Authentik；不支持 SAML）。每位人类成员随后在 **Settings → Sign-in methods** 下绑定自己的 Nexus 账号。外部身份提供方只负责鉴别“此人是谁”；其在 Nexus 内的角色、工作区权限与预算额度仍由现有的 Nexus 成员身份控制。配置启用后，`rho` 的浏览器 OAuth 登录以及 `cmctl` 的设备码登录（`cmctl login --device`）也都会统一走你的 SSO 提供方完成认证。

## 连接 GitLab 或通用 OIDC 提供方 {#connect-gitlab-or-an-oidc-provider}

1. 新建登录提供方并选择 **GitLab or OpenID Connect**。填写便于团队识别的显示名称，以及精确的 GitLab Issuer 地址（如 `https://gitlab.example.com`）。保存草稿并复制生成的回调 URL。在注册生产环境回调地址前，请务必先配好 Nexus 实例的规范 HTTPS `BASE_URL`。
2. 在 GitLab 中注册一个机密（Confidential）OAuth 应用，填入完全一致的重定向 URI，并勾选 `openid profile email` 权限范围（scopes）。将生成的 Application ID 与 Client Secret 填回 Nexus 提供方表单。客户端密钥在数据库中以只写加密方式保存，请务必将实例的加密主密钥纳入受保护的备份中。
3. 在浏览器中点击测试配置；验证通过后启用该提供方，登录页即会展示对应的登录按钮。若要绑定你自己的账号，请打开个人登录方式设置页，选择该提供方并确认页面显示的外部账号身份。
4. 邀请其他团队成员并让他们通过 GitLab 接受邀请。即使 GitLab 未公开返回成员邮箱，邀请记录本身也会提供受邀人预设的邮箱地址；但如果 GitLab 返回了已验证邮箱，则该邮箱必须与受邀邮箱一致。参阅 [GitLab OIDC 声明字段说明](https://docs.gitlab.com/integration/openid_connect_provider/#shared-information)。

如果你的反向代理记录访问日志，请针对 SSO 回调路径以及邀请 / 账号恢复链接剥离 URL 查询字符串（query string）——这些请求参数中携带着短效授权码或一次性恢复凭据。

若接入仅支持纯 OAuth 2.0 的提供方，请选择 **OAuth 2.0**，分别填写授权端点、令牌端点与已认证用户信息端点，并指定包含稳定唯一账号 ID 的响应字段（邮箱、昵称和用户名都可能在日后变更，不能充当主键）。以 GitLab 的纯 OAuth 模式为例，三个端点依次为 `/oauth/authorize`、`/oauth/token` 与 `/api/v4/user`，权限范围填 `read_user`，账号 ID 字段填 `id`。

## 注册新成员或绑定现有成员 {#register-or-connect-an-existing-member}

除非你的身份提供方本身只包含允许准入的企业员工集合，否则建议保持“仅限受邀注册”。如需开启免邀请自助注册，请使用封闭的企业内部 IdP，或配置必须所属的公司群组限制（接入公网 `GitLab.com` 时必须使用 OIDC 模式并填写精确的群组路径）。免邀请自助注册的新用户必须具备已验证邮箱，创建后默认获得普通 `member` 角色。

老成员再次登录时，系统严格按外部唯一账号 ID（subject）识别身份。如果某个尚未绑定的外部账号与现有的 Nexus 账号邮箱相同，请先用原有方式登录该 Nexus 账号，再到个人设置中主动绑定；已被他人绑定的外部账号无法被抢占认领。绑定完成后，即便你日后在身份提供方一侧修改了邮箱地址，现有的绑定登录依然不受影响。

## 强制要求企业单点登录 {#require-enterprise-sign-in}

建议先从混合模式（mixed mode）起步。Authentication 管理页会列出当前仍未绑定外部提供方的活跃成员名单。待包括所有者与管理员在内的全部活跃成员都绑定了已启用的 SSO 提供方后，即可将登录策略切换为 **SSO-only**（仅限单点登录），此后新发出的成员邀请也将强制要求通过企业 SSO 接受。终端用户可运行 `cmctl login --device` 或 `cmctl setup --device`，在浏览器中通过 SSO 批准终端显示的设备码。

- 只要成员还保有当前登录策略允许的其他可用登录方式，就可以自行解绑某个外部提供方（本地密码仅在混合模式下算作可用登录方式）。
- 禁用某个提供方会保留既有账号绑定关系，但阻止通过它发起新登录。若某项配置变更会导致任何一位活跃成员彻底失去最后一种登录方式，Nexus 会拒绝该变更；SSO-only 模式还强制要求全局至少保留一个处于启用状态的提供方。
- 在 SSO-only 模式开启期间，所有身份提供方均禁止删除。如需下线淘汰某个旧提供方，请先引导成员绑定新提供方、显式切回混合模式、禁用旧提供方，最后确认删除（该操作会一并清除关联的绑定记录与本地保存的客户端密钥；上游 OAuth 应用请在外部 IdP 中另行清理）。
- 调整提供方或切换登录策略后，已建立的登录会话仍遵循原有的过期与吊销规则。员工离职时请在 Nexus 中直接暂停或移除该成员，以立即切断其全部成员访问权限。

## 重连成员 {#reconnect-a-member}

当某位成员遗失了其唯一绑定的外部 SSO 身份时，请先通过贵组织的内部身份核验流程确认本人身份，随后在部署宿主机上为该存量 Nexus 成员签发一条一次性重连链接（若需替换某个旧提供方下的连接，请在第二个参数传入该旧提供方的公开 UUID）：

```sh
./cybros compose exec nexus bin/rails 'member_recovery:mint_sso[member@example.com,lost-provider-uuid]'
```

裸机部署请在 Nexus 目录下附带对应的生产 `RAILS_ENV` 执行相同的 Rails 任务；若原提供方已被删除，可省略第二个参数。请将生成的链接私密发送给该成员本人，由其通过当前启用的 SSO 提供方完成认证并确认替换绑定。该链接有效期为 15 分钟，签发瞬间会立即封禁该成员现有的登录会话与访问凭据；若链接超时过期，重新签发一条即可覆盖旧链接。对于已在 Nexus 中处于暂停或移除状态的用户，必须先由有权限的管理员恢复其活跃成员状态，才能执行重连。
