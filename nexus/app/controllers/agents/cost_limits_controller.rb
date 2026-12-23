class Agents::CostLimitsController < Agents::BaseController
  def update
    target = agent
    fields = params.expect(cost_limit: [:amount, :period])
    result = Users::UpdateCostLimit.call(
      user: target,
      cost_limit: fields[:amount],
      cost_limit_period: fields[:period]
    )
    case result.outcome
    when :updated
      redirect_to agent_path(target), notice: t("admin.users.cost_limit_saved")
    when :cost_unit_unconfigured
      redirect_to agent_path(target), alert: t("admin.users.cost_unit_required")
    when :not_active
      redirect_to agent_path(target), alert: t("admin.users.not_active")
    else
      redirect_to agent_path(target), alert: t("admin.users.invalid_cost_limit")
    end
  end
end
