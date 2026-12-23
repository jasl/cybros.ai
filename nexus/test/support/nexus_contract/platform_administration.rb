module Nexus
  module Contract
    class << self
      private

        def platform_usage
          counters = ModelUsageTimeBucket::COUNTER_COLUMNS.index_with(0).merge(
            request_count: 3, input_tokens: 900, output_tokens: 120, total_tokens: 1020,
            cost_amount: BigDecimal("0.040500000000000001"), cost_known_request_count: 3
          )
          totals = ModelUsageRollups::UsageReport.allocate.send(:render_counters, counters)
          report = { "unit" => "hour", "series" => [totals.merge("bucket_start_at" => "2026-10-15T00:00:00Z")],
            "totals" => totals }
          {
            "valid_report_fixture" => { "report" => report },
            "valid_analysis_fixture" => {
              "analysis" => {
                "unit" => "hour",
                "totals" => totals,
                "groups" => [{ "group" => { "provider_id" => "dev" } }.merge(totals)],
              },
            },
            "unknown_unit_fixture" => UNKNOWN_VALUE_FIXTURE,
            "unknown_unit_behavior" => "carry_unknown",
            "amount_encoding" => "decimal_string",
          }
        end
    end
  end
end
