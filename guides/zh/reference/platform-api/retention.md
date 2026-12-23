# Account 执行明细保留策略

```http
GET /api/v1/admin/account/retention
PATCH /api/v1/admin/account/retention
```

`GET` 读取当前 Account 的保留策略，`PATCH` 修改该策略。两个操作均要求活跃的人类 `owner` 或管理员通过 Platform 凭据或 API Session 进行认证，且遵循常规 Platform 家族的安全 Cookie 只读规则。Agent 凭据与执行器凭据无法访问本资源。

默认保留期为 90 天。设置正整数将启用定期清理回收；设为 `null` 则禁用自动清理。该策略仅作用于符合条件且已结束的执行明细数据，不会清理会话消息本身——会话正文与历史全文搜索始终保持可用。延长保留天数或禁用清理无法恢复此前已经被清理移除的历史明细。清理任务通过系统既有的后台定时计划异步执行。

```json
{
  "account": {
    "execution_details_retention_days": 180
  }
}
```

`PATCH` 接受相同的 JSON 封装结构。如需禁用清理，请显式传入 `null`。未知字段会被忽略。更新操作直接替换当前设置，无需客户端版本号或幂等键，并原样返回已接受的新值。

两个操作成功时均返回 `200` 及上方封装结构。认证失败返回 `401`；非管理员的人类 API Session 返回 `403 administrator_required`。缺少必填的 `account` 根对象返回 `400 parameter_missing`。传入非正数、小数或非数值等非法值时返回 `422 validation_failed`，且不修改现有设置。JSON `null` 与表单空字符串均按 Rails 可空整型转换规则处理。

人类 Web 设置页面路径为 `/admin/retention`。SDK 调用方可使用 `PlatformClient#retention.fetch` 与 `retention.update(execution_details_retention_days: days_or_nil)`。运维命令行中，`cmctl account retention` 用于读取，`cmctl account retention DAYS` 用于更新天数，`cmctl account retention off` 用于禁用自动清理。
