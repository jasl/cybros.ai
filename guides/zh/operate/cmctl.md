# cmctl

`cmctl` 是面向人类运维人员的 Nexus 命令行工具。它通过 Platform API 驱动与浏览器管理后台完全一致的供应商及账户设置操作：管理供应商连接、模型定义与凭据、订阅授权、可见性、保留策略以及账户计费单位。`cmctl` 不负责管理用户成员。它基于 Ruby 运行在 Linux 与 macOS 上，无需安装任何 JavaScript 运行时；默认 Docker 套件已将其内置封装为 `./cybros cmctl`。

## 登录与状态检查 {#log-in}

```sh
cmctl login --url http://localhost:3300
cmctl status
cmctl providers
cmctl models --workload text_generation
cmctl logout
```

在浏览器中打开 `cmctl` 打印的验证链接，核对终端显示的验证码并在 Nexus 页面点击批准即可完成登录（支持直接使用企业 SSO 登录）。对于允许密码登录的实例，可传入 `--email operator@example.com`（脚本中可配合 `--password-stdin`）并在隐藏回显提示符下输入密码。`cmctl logout` 会吊销服务端 API 会话并清除本地状态文件（传入 `--local` 则仅删除本地文件）。登录仅将 API 会话凭据与服务器 URL 保存在 `~/.cmctl/session.json`（文件权限 `0600`）中；可通过 `CMCTL_HOME` 环境变量或 `--home DIR` 切换其他配置目录，每个目录维护一个登录会话。临时密码必须先在 Nexus 浏览器中完成修改后才能用于登录。

## 交互式初始化向导 {#guided-setup}

```sh
cmctl setup --url http://localhost:3300
```

在邮箱提示处直接按回车即可进入浏览器设备码登录，或输入你的 Nexus 邮箱进行密码登录；也可传入 `cmctl setup --url URL --device` 直接走浏览器登录流程。

该向导（同样集成在 `rho setup` 与默认套件的 `./cybros setup` 中）仅在本次命令生命周期内以所有者或管理员身份建立临时登录会话，不会覆盖本地已保存的 `cmctl` 会话，并在退出时立即吊销该临时会话。向导会逐步引导你选择或新增模型供应商、安装或轮换 API Key（或引导完成 Codex 订阅浏览器授权）、自动发现或手动录入模型、配置上下文上限与工具调用支持，以及设置可选单价。整个向导过程不会发起任何付费推理请求。

## 管理供应商、密钥与模型 {#providers-keys-and-models}

```sh
cmctl account cost-unit USD
cmctl provider key set openai_api        # 无回显交互输入（传入 --stdin 从标准输入读取）
cmctl provider key clear openai_api
cmctl provider enable openai_api
cmctl provider disable openai_api
cmctl models --available --workload text_generation

cmctl provider add local --base-url http://127.0.0.1:11434/v1 \
  --api-format openai_compatible_chat --credentials none --display-name "Local models"
cmctl provider discover local
cmctl model add local/my-model --input-tokens 32768 --output-tokens 8192 --tools
cmctl provider show local

cmctl model hide openrouter/vendor/model
cmctl model unhide openrouter/vendor/model
cmctl model test REF
cmctl model invalidate REF
cmctl model restore REF
cmctl model edit REF --input-price 1.50 --output-price 6.00
cmctl model remove REF
cmctl model reset REF
cmctl provider reset ID
```

- `models` 返回完整的管理端模型目录，包括不可用的模型及其不可用原因；Agent 端则仅能发现当前可用的模型。此处的可用性是配置完整性检查，而非实时网络探测。
- `provider discover` 从供应商目录读取模型 ID 列表，不会推断模型能力或价格；若探测失败，既有配置保持不变。
- 每次写入都会先读取供应商当前版本号，遇到并发修改时返回 `stale_object` 错误，绝不盲目重试覆盖。
- `model test` 使用当前保存的人类会话发送固定连接测试请求；如需验证 Agent 侧真实调用链路，请运行 `rho run --model REF '...'`。

## 执行明细保留期 {#retention}

```sh
cmctl account retention
cmctl account retention 180
cmctl account retention off
```

用量汇总可在浏览器控制台中或通过 [Platform API](../reference/platform-api.md) 查阅；详见[保留策略、用量与成本](retention-usage-budgets.md)。
