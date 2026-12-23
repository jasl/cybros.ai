module API
  class UserQuotaPresenter
    def self.full(user, summary:)
      {
        public_id: user.public_id,
        kind: user.kind,
        handle: user.handle,
        display_name: user.display_name,
        email: user.human? ? user.email : nil,
        role: user.role,
        status: user.status,
        cost_limit: summary.cost_limit,
        cost_limit_period: summary.cost_limit_period,
        cost_limit_reached: summary.cost_limit_reached,
        usage: {
          current_month: summary.current_month,
          last_7_days: summary.last_7_days,
          total: summary.total,
          quota_spent_amount: summary.quota_spent_amount,
        },
        created_at: user.created_at,
      }
    end
  end
end
