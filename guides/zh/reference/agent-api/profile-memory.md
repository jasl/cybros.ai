---
title: "个人记忆集合"
description: "发现并管理人类或 Agent 自身的记忆集合及显式发言人主体。"
---

# 个人记忆集合（Profile memory collections）

使用[个人档案记忆集合端点](memory-collections.md#routes)发现或创建归属当前鉴权主体自身的记忆集合。

人类成员只能看到其自身的 `user` 集合；Agent 只能看到其自身的 `agent` 集合以及名下的 `speaker` 集合。创建 Agent/Speaker 集合时须显式传入 `speaker_public_id`；每一个 Agent/Speaker 组合都拥有各自独立的集合身份。Agent 绝不会获得其人类负责人的 `user` 私有记忆；共用同一位人类负责人或共用同一份预设（Preset）也不会共享各自的私有集合。

列表结果支持分页：`default=true` 用于筛选当前主体自身的默认集合；`default=true&speaker_public_id=UUID` 用于筛选特定 Agent/Speaker 组合的默认集合。任何读取请求都不会隐式创建集合。显式传入 `default: true` 的 Agent/Speaker 创建请求可以为尚未分配默认集合的配对初始化默认集合，但无法替换已被删除的默认集合。

获授权的声明方应用通过 [`profile/agents/{name}/memory_collections`](profile-agents.md#memory) 管理其名下命名 Agent 的集合；单凭人类负责人或账户管理员角色本身，不会获得私有 Agent 记忆或发言人记忆的管理权限。

后续的元数据更新、归档、恢复、删除及文档读写操作，统一使用集合 UUID 在 [`memory_collections`](memory-collections.md) 路径下执行。文档路径采用集合内相对路径（如 `notes.md`、`skills/review-checklist`）。同一个集合可以同时绑定到多个会话而不会转移其所有权。用户级与 Agent 级记忆资源独立于工作区的工具提供方覆盖设置。

## 带版本条件的写入 {#conditional-writes}

集合元数据与生命周期变更要求携带集合的 `lock_version`。文档内容写入要求携带文档自身的 `expected_public_id` 与 `expected_lock_version`。通过会话记忆绑定入口发起的文档写入还会额外锁定 `expected_collection_public_id`（包括针对尚不存在路径的新建）。这些版本条件彼此独立。遇到并发冲突时，调用方应重新审视待写入内容，切勿仅刷新最新版本号后便将旧快照推算出的旧文本自动重放覆盖。

完整的规则详见[文档版本条件契约](memory-collections.md#conditional-writes)。

## HTTP 响应状态码 {#http-response-status-codes}

[记忆集合通用状态码](memory-collections.md#common-status-codes)同样适用于个人档案名下的记忆集合。
