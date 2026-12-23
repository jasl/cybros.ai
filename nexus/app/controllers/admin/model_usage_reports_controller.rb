class Admin::ModelUsageReportsController < Admin::BaseController
  def show
    now = Time.current
    @analysis = ModelUsageRollups::Analysis.call(account: Current.account, from: now - 7.days, to: now).report
    members = Current.account.users.members.where(kind: :human).order_by_display_name.to_a
    @member_usage = Users::UsageSummary.for_users(members, account: Current.account, now: now)
    @ranked_members = members.sort_by do |user|
      entry = @member_usage.fetch(user.public_id)
      [
        -BigDecimal(entry.current_month.fetch("cost_amount")),
        -BigDecimal(entry.total.fetch("cost_amount")),
        -entry.total.fetch("total_tokens"),
        user.id,
      ]
    end
  end
end
