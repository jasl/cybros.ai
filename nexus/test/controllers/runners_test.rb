require "test_helper"

# Every Runner has one Human manager, so this surface follows management authority rather than
# assignment scope.
class RunnersTest < ActionDispatch::IntegrationTest
  setup do
    @owner = users(:owner)
    @member = users(:member)
    sign_in_as @owner
  end

  test "the index lists every runner managed by the signed-in human and shows its scope" do
    connect_runner(manager: @owner, registration_identifier: "mine-private",
      display_name: "My laptop")
    connect_runner(manager: @owner, registration_identifier: "mine-wide",
      display_name: "My farm", assignment_scope: :account_wide)
    connect_runner(manager: @member, registration_identifier: "theirs",
      display_name: "Their laptop")
    application = connect_agent_session(steward: @owner, agent_identifier: "my-application").executor_access_token.executor
    application.announce(services: { "agent" => { "tools" => [] }, "runner" => { "tools" => [] } })
    private_runner = @owner.managed_executors.find_by!(registration_identifier: "mine-private")
    account_wide_runner = @owner.managed_executors.find_by!(registration_identifier: "mine-wide")
    their_runner = @member.managed_executors.sole

    get runners_path

    assert_response :success
    assert_select "title", text: /My runners/
    assert_select "a[href=?]", runner_connection_path, text: "Connect runner"
    assert_select "li[data-runner-id='#{private_runner.public_id}']", text: /Human-private.*Ready/m do
      assert_select "a[href=?]", runner_path(private_runner), text: private_runner.display_name, count: 1
      assert_select "button[data-turbo-confirm]", count: 0
    end
    assert_select "li[data-runner-id='#{account_wide_runner.public_id}']", text: /Account-wide/
    assert_select "li[data-runner-id='#{application.public_id}']", count: 0
    assert_select "li[data-runner-id='#{their_runner.public_id}']", count: 0
    assert_select "body", text: /mine-private|mine-wide/, count: 0
    assert_select "body", text: /Installation ID/, count: 0
  end

  # PRESENCE beside each machine (r-modes M4): the pong-verified socket's
  # word, the contact sample as the tooltip — display, never a gate.
  test "the index shows each runner's presence" do
    NexusServer.register
    online = connect_runner(manager: @owner, registration_identifier: "online", display_name: "Online box")
      .executor_access_token.executor
    offline = connect_runner(manager: @owner, registration_identifier: "offline", display_name: "Offline box")
      .executor_access_token.executor
    unseen = connect_runner(manager: @owner, registration_identifier: "unseen", display_name: "Unseen box")
      .executor_access_token.executor
    online.update!(last_seen_at: Time.current)
    online.mark_connected("socket-1")
    offline.update!(last_seen_at: 3.minutes.ago)

    get runners_path

    assert_response :success
    assert_select "dt", text: "Presence"
    assert_select "dt", text: "Last seen", count: 0
    assert_select "li[data-runner-id='#{online.public_id}'] dd span[title='#{online.reload.last_seen_at.iso8601}']",
      text: /Online/
    assert_select "li[data-runner-id='#{offline.public_id}'] dd", text: /Offline · last seen 3 minutes ago/
    assert_select "li[data-runner-id='#{unseen.public_id}'] dd", text: /Not yet seen/
  end

  # Both machine kinds answer to their manager and share the one revoke surface; the page says which
  # is which beside the name.
  test "the index names each machine's kind: a tools provider lists beside a runner" do
    connect_runner(manager: @owner, registration_identifier: "mine-runner", display_name: "My laptop")
    connect_runner(manager: @owner, registration_identifier: "mine-provider", display_name: "My memory service",
      executor_kind: :tool_provider)
    runner = @owner.managed_executors.find_by!(registration_identifier: "mine-runner")
    provider = @owner.managed_executors.find_by!(registration_identifier: "mine-provider")

    get runners_path

    assert_response :success
    assert_select "li[data-runner-id='#{runner.public_id}']" do
      assert_select "[data-executor-kind]", text: "Runner"
    end
    assert_select "li[data-runner-id='#{provider.public_id}']", text: /My memory service/ do
      assert_select "[data-executor-kind]", text: "Tools provider"
      assert_select "a[href=?]", runner_path(provider), text: provider.display_name, count: 1
    end
  end

  test "the index query count does not grow with the number of displayed runners" do
    connect_runner(manager: @owner, registration_identifier: "runner-0")

    get runners_path
    assert_response :success
    one_runner_queries = page_render_query_count { get runners_path }

    5.times do |index|
      connect_runner(manager: @owner,
        registration_identifier: "runner-#{index + 1}")
    end
    six_runner_queries = page_render_query_count { get runners_path }

    assert_response :success
    assert_select "li[data-runner-id]", 6
    assert_operator one_runner_queries, :>, 0
    assert_equal one_runner_queries, six_runner_queries,
      "rendering more runner rows must not add SQL queries"
  end

  test "the index labels the logical registration time rather than its latest re-pair" do
    registered_at = 2.days.ago.change(usec: 0)
    travel_to registered_at do
      connect_runner(manager: @owner, registration_identifier: "mine",
        display_name: "Original laptop")
    end
    runner = @owner.managed_executors.sole

    connect_runner(manager: @owner, registration_identifier: "mine",
      display_name: "Replacement laptop")

    assert_equal registered_at, runner.reload.created_at
    assert_equal "Replacement laptop", runner.display_name

    get runners_path

    assert_response :success
    assert_select "dt", text: "Registered"
    assert_select "dt", text: "Connected", count: 0
    assert_select "li[data-runner-id='#{runner.public_id}']" do
      assert_select "time[datetime=?][title=?]", registered_at.iso8601, registered_at.iso8601
    end
  end

  test "an account-wide runner remains manageable by its manager" do
    connect_runner(manager: @owner, registration_identifier: "farm", display_name: "Farm",
      assignment_scope: :account_wide)
    runner = @owner.managed_executors.sole

    get runners_path

    assert_response :success
    assert_select "li[data-runner-id='#{runner.public_id}']", text: /Account-wide/
    delete runner_credentials_path(runner.public_id)
    assert_redirected_to runner_path(runner)
    assert_predicate runner.reload, :active?
  end

  test "revoking credentials fences authentication but keeps the address" do
    result = connect_runner(manager: @owner)
    runner = @owner.managed_executors.sole

    delete runner_credentials_path(runner.public_id)

    assert_redirected_to runner_path(runner)
    assert_equal I18n.t("runners.credentials.destroy.revoked"), flash[:notice]
    assert_predicate runner.reload, :active?
    assert_nil AccessToken.authenticate_executor_token(result.executor_access_secret)

    get runners_path
    assert_response :success
    assert_select "li[data-runner-id='#{runner.public_id}']" do
      assert_select "dd", text: "No credential"
    end
  end

  test "revoking the runner is terminal" do
    result = connect_runner(manager: @owner)
    runner = @owner.managed_executors.sole

    delete runner_path(runner.public_id)

    assert_redirected_to runner_path(runner)
    assert_equal I18n.t("runners.destroy.revoked"), flash[:notice]
    assert_predicate runner.reload, :revoked?
    assert_nil AccessToken.authenticate_executor_token(result.executor_access_secret)

    terminal_epoch = runner.credential_epoch
    delete runner_credentials_path(runner.public_id)
    assert_redirected_to runner_path(runner)
    assert_equal terminal_epoch, runner.reload.credential_epoch,
      "a stale credentials URL must not mutate a terminal registration"

    get runners_path
    assert_response :success
    assert_select "body", text: /No runners connected/
    assert_select "body", text: /follow the link it prints/
    assert_select "a", text: "Connect a device", count: 0
  end

  test "another human's runner is not found rather than forbidden" do
    connect_runner(manager: @member, registration_identifier: "theirs")
    theirs = @member.managed_executors.sole

    delete runner_path(theirs.public_id)
    assert_response :not_found
    delete runner_credentials_path(theirs.public_id)
    assert_response :not_found
    assert_predicate theirs.reload, :active?
  end

  test "the surface requires an authenticated human" do
    sign_out
    get runners_path
    assert_redirected_to new_session_path(return_to: runners_path)
  end

  private

    def page_render_query_count
      count = 0
      page_rows_loaded = false
      subscriber = lambda do |_name, _started, _finished, _unique_id, payload|
        next if payload[:cached] || payload[:name] == "SCHEMA"

        page_rows_loaded ||= payload[:sql].include?('FROM "executors"') &&
          payload[:sql].include?("ORDER BY")
        next unless page_rows_loaded

        count += 1 if payload[:sql].match?(
          /FROM "(?:users|access_tokens|refresh_tokens|refresh_token_families)"/
        )
      end

      connection = ActiveRecord::Base.lease_connection
      connection.clear_query_cache
      connection.materialize_transactions
      ActiveSupport::Notifications.subscribed(subscriber, "sql.active_record") { yield }
      count
    end
end
