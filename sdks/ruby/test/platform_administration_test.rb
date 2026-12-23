require "test_helper"
require_relative "support/contract_fixtures"

class PlatformAdministrationTest < Minitest::Test
  def pack(name) = CybrosAgentTest::ContractFixtures.pack("platform_#{name}.json")

  def client(script)
    @transport = CybrosAgentTest::FakeTransport.new(script)
    CybrosAgent::PlatformClient.new(base_url: "https://nexus.example", credential: "platform-key", transport: @transport)
  end

  def test_usage_report_keeps_exact_money_and_infrastructure_filters
    fixture = pack("usage")
    report = client([[200, {}, fixture.fetch("valid_report_fixture")]]).model_usage.report(
      from: "2026-10-15T00:00:00Z", to: "2026-10-15T01:00:00Z", unit: "hour",
      provider_id: "provider", catalog_model_ref: "provider/model",
      workload: "text_generation", status: "succeeded"
    )
    assert_equal 3, report.totals.request_count
    assert_equal "0.040500000000000001", report.totals.cost_amount
    assert_equal "2026-10-15T00:00:00Z", report.series.first.bucket_start_at
    assert report.totals.cost_complete
    request = @transport.requests.first
    assert_equal "/api/v1/admin/model_usage/report", request.fetch(:path)
    assert_equal "provider/model", request.fetch(:params).fetch("catalog_model_ref")
    assert_equal 7, request.fetch(:params).size
    unknown_report = fixture.fetch("valid_report_fixture").fetch("report").merge("unit" => fixture.fetch("unknown_unit_fixture"))
    unknown = client([[200, {}, { "report" => unknown_report }]]).model_usage.report(from: "from", to: "to")
    assert_equal "zz_unknown_value", unknown.unit
  end

  def test_admin_users_and_agent_cost_limits
    counters = {
      "request_count" => 2, "input_tokens" => 100, "cache_read_tokens" => 50,
      "cache_creation_tokens" => 0, "output_tokens" => 25, "reasoning_tokens" => 0,
      "total_tokens" => 125, "cost_amount" => "1.25", "cost_complete" => true,
    }
    user_payload = {
      "public_id" => "01900000-0000-7000-8000-000000000777",
      "kind" => "human",
      "handle" => "alice",
      "display_name" => "Alice",
      "email" => "alice@example.com",
      "role" => "member",
      "status" => "active",
      "cost_limit" => "50.0",
      "cost_limit_period" => "monthly",
      "cost_limit_reached" => false,
      "usage" => {
        "current_month" => counters,
        "last_7_days" => counters,
        "total" => counters,
        "quota_spent_amount" => "1.25",
      },
      "created_at" => "2026-11-25T00:00:00Z",
    }
    sdk = client([
      [200, {}, { "users" => [user_payload], "pagination" => { "next_after" => nil } }],
      [200, {}, { "user" => user_payload }],
      [200, {}, { "user" => user_payload }],
      [200, {}, { "user" => user_payload.merge("kind" => "agent", "email" => nil) }],
    ])
    listed = sdk.users.list(limit: 10)
    assert_equal 1, listed.items.length
    assert_equal "50.0", listed.items.first.cost_limit
    assert_equal "monthly", listed.items.first.cost_limit_period

    fetched = sdk.users.fetch(user_payload.fetch("public_id"))
    assert_equal "1.25", fetched.usage.current_month.cost_amount

    updated = sdk.users.set_cost_limit(user_payload.fetch("public_id"), amount: "50.0", period: "monthly")
    assert_equal "50.0", updated.cost_limit

    agent_updated = sdk.agents.agent("01900000-0000-7000-8000-000000000888").set_cost_limit(amount: "10.0", period: "total")
    assert_equal "agent", agent_updated.kind
  end
end
