require "test_helper"

class UserUsageAndCostLimitsTest < ActionDispatch::IntegrationTest
  include InvocationHarness

  setup do
    @account = accounts(:cybros)
    @owner = users(:owner)
    @admin = users(:curator)
    @admin.update!(role: :admin)
    @member = users(:member)
    @agent = users(:agent)
    DevModelLane.ensure_enabled!(@account)
    @account.update!(cost_unit: "USD")
  end

  test "monthly cost limit resets across UTC month boundaries while total limit counts all-time spend" do
    now = Time.current.utc
    last_month = (now.beginning_of_month - 2.days).noon
    this_month = now.beginning_of_month + 1.hour

    record_spend(payer: @member, consumer: @member, amount: "18.0", recorded_at: last_month, tokens: 18_000)
    record_spend(payer: @member, consumer: @agent, amount: "5.0", recorded_at: this_month, tokens: 5_000)

    @member.update!(cost_limit: "10.0", cost_limit_period: "monthly")
    assert_not @member.cost_limit_reached?(now: this_month + 1.minute),
      "18 USD last month + 5 USD this month is under the 10 USD monthly cap"

    @member.update!(cost_limit_period: "total")
    assert @member.cost_limit_reached?(now: this_month + 1.minute),
      "23 USD cumulative exceeds the 10 USD total cap"

    @member.update!(cost_limit: "4.0", cost_limit_period: "monthly")
    assert @member.cost_limit_reached?(now: this_month + 1.minute),
      "5 USD this month (including stewarded agent work) reaches the 4 USD monthly cap"

    # Agent-level independent limit gates only that agent without blocking its human steward
    @member.update!(cost_limit: "100.0", cost_limit_period: "monthly")
    @agent.update!(cost_limit: "4.0", cost_limit_period: "monthly")
    assert @agent.cost_limit_reached?(now: this_month + 1.minute)
    assert_not @member.cost_limit_reached?(now: this_month + 1.minute)
  end

  test "Platform API lists per-user usage and updates or clears Human and Agent cost limits" do
    now = Time.current.utc
    record_spend(payer: @member, consumer: @agent, amount: "3.25", recorded_at: now - 1.hour, tokens: 4_200)

    owner_token = create_access_token_fixture(user: @owner, name: "Owner Platform", plane: :platform)
    admin_token = create_access_token_fixture(user: @admin, name: "Admin Platform", plane: :platform)
    member_token = create_access_token_fixture(user: @member, name: "Member Platform", plane: :platform)
    owner_headers = { "Authorization" => "Bearer #{owner_token.secret}" }
    admin_headers = { "Authorization" => "Bearer #{admin_token.secret}" }
    member_headers = { "Authorization" => "Bearer #{member_token.secret}" }

    # Non-admin human is forbidden from listing users
    get "/api/v1/admin/users", headers: member_headers
    assert_response :forbidden

    # Admin reads per-user usage breakdown
    get "/api/v1/admin/users", headers: admin_headers
    assert_response :ok
    rows = response.parsed_body.fetch("users")
    member_row = rows.find { |u| u.fetch("public_id") == @member.public_id }
    assert_not_nil member_row
    assert_equal "3.25", member_row.dig("usage", "current_month", "cost_amount")
    assert_equal 4_200, member_row.dig("usage", "current_month", "total_tokens")
    assert_nil member_row.fetch("cost_limit")

    # Admin sets monthly limit on member -> reached!
    put "/api/v1/admin/users/#{@member.public_id}/cost_limit",
      params: { cost_limit: { amount: "3.00", period: "monthly" } },
      headers: admin_headers, as: :json
    assert_response :ok
    updated = response.parsed_body.fetch("user")
    assert_equal "3.0", updated.fetch("cost_limit")
    assert_equal "monthly", updated.fetch("cost_limit_period")
    assert_equal true, updated.fetch("cost_limit_reached")

    # Non-owner admin cannot modify owner's cost limit, but owner can
    put "/api/v1/admin/users/#{@owner.public_id}/cost_limit",
      params: { cost_limit: { amount: "100.0", period: "monthly" } },
      headers: admin_headers, as: :json
    assert_response :forbidden
    assert_equal "installation_owner_protected", response.parsed_body.dig("error", "code")

    put "/api/v1/admin/users/#{@owner.public_id}/cost_limit",
      params: { cost_limit: { amount: "100.0", period: "monthly" } },
      headers: owner_headers, as: :json
    assert_response :ok
    assert_equal "100.0", response.parsed_body.dig("user", "cost_limit")

    # Clear member cost limit with null
    put "/api/v1/admin/users/#{@member.public_id}/cost_limit",
      params: { cost_limit: { amount: nil, period: "monthly" } },
      headers: admin_headers, as: :json
    assert_response :ok
    assert_nil response.parsed_body.dig("user", "cost_limit")
    assert_equal false, response.parsed_body.dig("user", "cost_limit_reached")

    # Steward sets independent cost limit on their own Agent
    steward_token = create_access_token_fixture(user: @agent.steward, name: "Steward Platform", plane: :platform)
    put "/api/v1/agents/#{@agent.public_id}/cost_limit",
      params: { cost_limit: { amount: "2.50", period: "total" } },
      headers: { "Authorization" => "Bearer #{steward_token.secret}" }, as: :json
    assert_response :ok
    agent_quota = response.parsed_body.fetch("user")
    assert_equal "agent", agent_quota.fetch("kind")
    assert_equal "2.5", agent_quota.fetch("cost_limit")
    assert_equal "total", agent_quota.fetch("cost_limit_period")
    assert_equal true, agent_quota.fetch("cost_limit_reached")
  end

  test "Admin HTML console displays platform usage, member breakdown, user quota form, and steward agent quota form" do
    record_spend(payer: @member, consumer: @agent, amount: "7.50", recorded_at: 1.hour.ago, tokens: 9_000)

    sign_in_as(@owner)

    get admin_model_usage_path
    assert_response :ok
    assert_select "[data-member-usage-id='#{@member.public_id}']", 1
    assert_includes response.body, "7.5"

    get admin_users_path
    assert_response :ok
    assert_select "tr[data-user-id='#{@member.public_id}']", 1

    get admin_user_path(@member)
    assert_response :ok
    patch admin_user_cost_limit_path(@member), params: { cost_limit: { amount: "25.00", period: "monthly" } }
    assert_redirected_to admin_user_path(@member)
    assert_equal BigDecimal("25.0"), @member.reload.cost_limit
    assert_equal "monthly", @member.cost_limit_period

    sign_in_as(@agent.steward)
    get agent_path(@agent)
    assert_response :ok
    patch agent_cost_limit_path(@agent), params: { cost_limit: { amount: "5.00", period: "total" } }
    assert_redirected_to agent_path(@agent)
    assert_equal BigDecimal("5.0"), @agent.reload.cost_limit
    assert_equal "total", @agent.cost_limit_period

    # Ordinary member inspects their own usage, limit, and remaining allowance on Settings -> Profile
    sign_out
    sign_in_as(@member)
    get settings_profile_path
    assert_response :ok
    assert_select "[data-quota-progress]", 1
    assert_includes response.body, "17.5 USD"
    assert_includes response.body, "25.0 USD"
  end

  private

    def record_spend(payer:, consumer:, amount:, recorded_at:, tokens:)
      UsageRecord.create!(
        account: @account,
        idempotency_key: SecureRandom.uuid_v7,
        model_invocation_public_id: SecureRandom.uuid_v7,
        attempt_ordinal: 1,
        payer_user_public_id: payer.public_id,
        consumer_user_public_id: consumer.public_id,
        provider_id: "dev",
        catalog_model_ref: "dev/mock-priced",
        wire_model_id: "mock-priced",
        workload: "text_generation",
        purpose: "conversation",
        service_class: "interactive",
        admission_shape: "priced",
        status: "succeeded",
        recorded_at: recorded_at,
        input_tokens: tokens / 2,
        output_tokens: tokens / 2,
        total_tokens: tokens,
        cost_amount: amount,
        cost_unit: "USD"
      )
    end
end
