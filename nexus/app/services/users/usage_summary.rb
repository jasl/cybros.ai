module Users
  # Batch usage reader over UsageRecord for Human payers (covering their own work
  # plus all stewarded Agents) and individual Agent consumers, with zero N+1 queries.
  class UsageSummary
    EMPTY_COUNTERS = ModelUsageRollups::Counters.render(
      UsageRecord::ROLLUP_COUNTER_COLUMNS.index_with(0)
    ).freeze

    Entry = Data.define(:user_public_id, :current_month, :last_7_days, :total,
      :cost_limit, :cost_limit_period, :quota_spent_amount, :cost_limit_reached) do
      def to_h
        {
          "current_month" => current_month,
          "last_7_days" => last_7_days,
          "total" => total,
          "cost_limit" => cost_limit,
          "cost_limit_period" => cost_limit_period,
          "quota_spent_amount" => quota_spent_amount,
          "cost_limit_reached" => cost_limit_reached,
        }
      end
    end

    def self.for_user(user, now: Time.current)
      for_users([user], account: user.account, now: now).fetch(user.public_id)
    end

    def self.for_users(users, account:, now: Time.current)
      rows = Array(users)
      return {} if rows.empty?

      utc_now = now.utc
      month_start = utc_now.beginning_of_month
      week_start = utc_now - 7.days

      humans, agents = rows.partition(&:human?)
      month_map = {}
      week_map = {}
      total_map = {}

      if humans.any?
        ids = humans.map(&:public_id)
        month_map.merge!(grouped_counters(account.id, :payer_user_public_id, ids, from: month_start))
        week_map.merge!(grouped_counters(account.id, :payer_user_public_id, ids, from: week_start))
        total_map.merge!(grouped_counters(account.id, :payer_user_public_id, ids, from: nil))
      end

      if agents.any?
        ids = agents.map(&:public_id)
        month_map.merge!(grouped_counters(account.id, :consumer_user_public_id, ids, from: month_start))
        week_map.merge!(grouped_counters(account.id, :consumer_user_public_id, ids, from: week_start))
        total_map.merge!(grouped_counters(account.id, :consumer_user_public_id, ids, from: nil))
      end

      rows.to_h do |user|
        pid = user.public_id
        current_month = month_map.fetch(pid, EMPTY_COUNTERS)
        last_7_days = week_map.fetch(pid, EMPTY_COUNTERS)
        total = total_map.fetch(pid, EMPTY_COUNTERS)
        period = user.cost_limit_period
        quota_spent = period == "monthly" ? current_month.fetch("cost_amount") : total.fetch("cost_amount")
        reached = !user.cost_limit.nil? && BigDecimal(quota_spent) >= user.cost_limit

        [
          pid,
          Entry.new(
            user_public_id: pid,
            current_month: current_month,
            last_7_days: last_7_days,
            total: total,
            cost_limit: user.cost_limit&.to_s("F"),
            cost_limit_period: period,
            quota_spent_amount: quota_spent,
            cost_limit_reached: reached
          ),
        ]
      end
    end

    class << self
      private

        def grouped_counters(account_id, column, public_ids, from:)
          scope = UsageRecord.where(account_id: account_id, column => public_ids)
          scope = scope.where(recorded_at: from..) if from
          scope.group(column)
            .pluck(column, *ModelUsageRollups::Counters.selections)
            .to_h do |public_id, *values|
              counters = UsageRecord::ROLLUP_COUNTER_COLUMNS.zip(values).to_h
              [public_id, ModelUsageRollups::Counters.render(counters)]
            end
        end
    end
  end
end
