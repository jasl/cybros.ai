# 交给 Agent 自动安装

如果某个编程智能体（如 Claude Code、Codex 或 Cursor）拥有目标机器的终端访问权限，你可以直接将以下提示词发给它，让它替你完成默认套件的安装与验证：

```text
Help me install Cybros (Nexus + rho) on this machine and reach my first conversation.
Use the public source and guides at https://github.com/jasl/cybros.ai on main,
or my existing checkout. Follow the rolling installation instructions.

Read the "Install the stack" and "Your first conversation" guides first. Check that
Docker is running and Compose v2 is available; help me resolve missing prerequisites.
Use the documented stack installer with local-only access and the default
installation directory unless I specify otherwise. Preserve existing settings
and data. In a noninteractive shell, pass --yes to the documented installer.
Open the ordinary rho URL. Guide me through Connect to Nexus, direct first-owner
creation, application authorization and the return to rho. Configure a model
provider in rho's Nexus sidebar panel (or Nexus administration), then choose the
default model under Settings > Defaults. The default installation requires no setup secret or
extra terminal step. If the operator
explicitly configured NEXUS_SETUP_SECRET, use the private instructions shown by
./cybros instructions for that optional check.
For a home-server deployment, use the documented explicit LAN HTTP mode if I
choose it; ordinary users should not need an SSH tunnel.

Let me create the Nexus account and enter provider credentials directly in the
browser. Keep private setup links and other secrets out of chat and shared logs;
no secrets.env lookup is needed. Existing registrations reconnect through the
same OAuth approval flow; logging in to a connected instance preserves its work.
Check service health, rho's connection and available models as setup progresses.
Give me the installation directory and saved browser URLs, and walk me through
the first-conversation guide. Report any remaining steps clearly; service health
alone does not prove that a model request works.
```

这段提示词有意将以下关键操作保留给你本人亲自完成：

- 创建首个所有者（Owner）账号以及输入模型供应商凭据均在你自己的浏览器中直接操作，绝不会出现在智能体的对话上下文中。
- 私密初始化链接与 `secrets.env` 不会进入聊天记录或共享日志。
- 智能体会替你检查服务健康状态与可用模型发现结果，但模型推理链路是否真正打通，最终由你自己发起的第一条真实对话来确认。
