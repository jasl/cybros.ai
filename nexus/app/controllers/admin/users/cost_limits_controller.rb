class Admin::Users::CostLimitsController < Admin::BaseController
  def update
    member = Current.account.users.members.where(kind: :human).find_by!(public_id: params[:user_id])
    if member.owner? && !Current.user.owner?
      return redirect_to admin_user_path(member), alert: t("admin.users.owner_protected")
    end

    fields = params.expect(cost_limit: [:amount, :period])
    result = Users::UpdateCostLimit.call(
      user: member,
      cost_limit: fields[:amount],
      cost_limit_period: fields[:period]
    )
    case result.outcome
    when :updated
      redirect_to admin_user_path(member), notice: t("admin.users.cost_limit_saved")
    when :cost_unit_unconfigured
      redirect_to admin_user_path(member), alert: t("admin.users.cost_unit_required")
    when :not_active
      redirect_to admin_user_path(member), alert: t("admin.users.not_active")
    else
      redirect_to admin_user_path(member), alert: t("admin.users.invalid_cost_limit")
    end
  end
end
