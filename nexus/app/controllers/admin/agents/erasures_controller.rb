class Admin::Agents::ErasuresController < Admin::BaseController
  def create
    result = Users::EraseRemoved.call(account: Current.account)
    if result.erased.positive?
      redirect_to admin_agents_path(status: :removed),
        notice: t("admin.agents.erasures.created", count: result.erased, pending: result.pending)
    elsif result.pending.positive?
      redirect_to admin_agents_path(status: :removed),
        alert: t("admin.agents.erasures.pending", count: result.pending)
    else
      redirect_to admin_agents_path, notice: t("admin.agents.erasures.empty")
    end
  end
end
