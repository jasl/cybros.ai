# 恢复会话成本上限挂起

当某个 Conversation 的累计已知成本达到其成本上限（cost limit）时，Nexus 会拒绝启动新的有定价模型工作。请先调高或清除该上限，再显式恢复失败的工作——仅保存新上限本身不会自动恢复执行。

## 查看并修改成本上限 {#review-and-change-the-limit}

1. 打开报出成本上限失败的 Conversation 或对应 Task。
2. 打开成本上限编辑器，核对当前已知累计成本及其统计范围、当前上限值以及账户计费单位。
3. 输入更高的上限金额，或将输入框留空以移除上限（`0` 也是合法的上限值）。保存后返回原失败 Task 或回复位置。

修改成本上限要求对该 Conversation 拥有完整权限（`full`）且对所在 Workspace 拥有写权限。即使 Conversation 本身处于已归档状态，仍允许单独修改其成本上限；但已归档的 Workspace 禁止任何修改。如果保存前有其他编辑修改了该 Conversation，表单会保留你输入的金额并展示最新当前值，请核对后再显式重试保存。

该上限统计的是当前 Conversation 自身的已知累计成本。它不是预扣冻结机制，也不是严格的封顶账单：已获准放行的并发调用仍会执行完毕，未知成本则继续保持未知。子会话、分支（fork）与侧边分支（Side）各自拥有独立的累计总额与上限设置，详见[用量与成本控制](../build/usage-and-cost.md)。

## 重试失败的 Task {#retry-a-failed-task}

1. 返回原失败的 Task（如果是上下文压缩 Task 触及了成本上限，同样返回该压缩 Task）。
2. 检查错误详情，并在 Task 提供重试操作时点击 **Retry**。
3. 沿同一条 Run 跟踪后续执行直至产出结果。

重试会完整保留已执行成功的工具调用、工具结果以及等待其结果的下游节点，而不会重放整段会话。**Resume** 仅用于恢复手动暂停的 Run，无法修复已失败的 Task；单纯调高上限也不会自动清除失败状态。

即使所属 Conversation 已被归档，此前已受理的工作依然可以重试；已被显式停止、被新候选替换或已被保留策略回收的工作，仍受各自既有的恢复限制约束。

## 重新生成直接回复 {#regenerate-a-direct-reply}

对于没有挂起 Run 可供就地修复的直接回复（direct reply），请先在 Nexus 中调高或移除会话成本上限，随后回到客户端应用或 SDK 中发起重新生成（regenerate）或继续对话。浏览器控制台会保留该失败候选并说明下一步指引，但不会直接在浏览器中新建候选回答；仅调高上限本身也不会启动任何工作。

重新生成会沿用所选回复在受理时捕获的配置，并可能产生新的模型或工具费用。凡是存在挂起 Run 的执行，都应通过其原始失败 Task 进行就地重试修复。有关重新生成的准入条件与重放行为，请参阅[轮次契约参考](../reference/agent-api/conversation-turns.md)。

## 下一步 {#next}

- [整理与归档会话](organize-conversation.md)
- [查看并恢复运行工作](work-console.md)
- [错误处理与恢复](../build/errors-and-recovery.md)
- [会话成本上限参考](../reference/agent-api/conversations.md#cost-limits)
