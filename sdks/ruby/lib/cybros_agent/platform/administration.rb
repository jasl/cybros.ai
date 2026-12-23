module CybrosAgent
  module Platform
    UsageCounters = Data.define(:request_count, :input_tokens, :cache_read_tokens, :cache_creation_tokens,
      :output_tokens, :reasoning_tokens, :total_tokens, :cost_amount, :cost_complete)
    UsagePoint = Data.define(:bucket_start_at, *UsageCounters.members)
    UsageReport = Data.define(:unit, :series, :totals)
    UserUsageBreakdown = Data.define(:current_month, :last_7_days, :total, :quota_spent_amount)
    UserQuota = Data.define(:public_id, :kind, :handle, :display_name, :email, :role, :status,
      :cost_limit, :cost_limit_period, :cost_limit_reached, :usage, :created_at)

    module AdministrationProjections
      include Api::WorkspaceProjections
      include Api::Fields

      COUNTERS = { request_count: :integer, input_tokens: :integer, cache_read_tokens: :integer,
        cache_creation_tokens: :integer, output_tokens: :integer, reasoning_tokens: :integer,
        total_tokens: :integer, cost_amount: :string, cost_complete: :boolean }.freeze
      SHAPES = {
        UsageCounters => COUNTERS,
        UsagePoint => COUNTERS.merge(bucket_start_at: :string),
        UsageReport => { unit: :string, series: [:shapes, UsagePoint], totals: [:shape, UsageCounters] },
        UserUsageBreakdown => {
          current_month: [:shape, UsageCounters],
          last_7_days: [:shape, UsageCounters],
          total: [:shape, UsageCounters],
          quota_spent_amount: :string,
        },
        UserQuota => {
          public_id: :string, kind: :string, handle: :nullable_string, display_name: :nullable_string,
          email: :nullable_string, role: :string, status: :string,
          cost_limit: :nullable_string, cost_limit_period: :string, cost_limit_reached: :boolean,
          usage: [:shape, UserUsageBreakdown], created_at: :string,
        },
      }.freeze
    end

    class Users
      include AdministrationProjections

      PATH = "/api/v1/admin/users".freeze

      def initialize(dispatch:)
        @dispatch = dispatch
      end

      def list(after: nil, limit: nil)
        page(UserQuota, @dispatch.call(PATH, params: query(after:, limit:)), "users")
      end

      def fetch(public_id)
        shape(UserQuota, @dispatch.call("#{PATH}/#{path_segment(public_id, "public_id")}"), "user")
      end

      def set_cost_limit(public_id, amount:, period: Api::UNSET)
        payload = fields(amount: amount, period: period)
        target = "#{PATH}/#{path_segment(public_id, "public_id")}/cost_limit"
        shape(UserQuota, @dispatch.call(target, method: :put, body: { "cost_limit" => payload }), "user")
      end
    end

    class ModelUsage
      include AdministrationProjections

      def initialize(dispatch:)
        @dispatch = dispatch
      end

      def report(from:, to:, unit: nil, provider_id: nil, catalog_model_ref: nil, workload: nil, status: nil)
        params = query(from:, to:, unit:, provider_id:, catalog_model_ref:, workload:, status:)
        shape(UsageReport, @dispatch.call("/api/v1/admin/model_usage/report", params:), "report")
      end
    end
  end
end
