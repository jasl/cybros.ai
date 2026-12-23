require "support/runner_loop_fixtures"

class DeadlineExtensionTest < Minitest::Test
  include RunnerLoopFixtures

  def test_renewals_follow_each_granted_window_instead_of_the_original_long_park
    now = 0.0
    answers = [[46_785.0, "second", 3_600.0], [48_585.0, "third", 3_600.0], nil]
    extension = Rho::Env::DeadlineExtension.new(
      park_seconds: 86_400.0, deadline_at: "first", clock: -> { now }
    ) { answers.shift }

    now = extension.due_at
    assert_equal 43_200.0, now
    assert_equal 46_785.0, extension.call
    assert_equal 45_000.0, extension.due_at
    assert_operator extension.due_at, :<, 46_785.0

    now = extension.due_at
    assert_equal 48_585.0, extension.call
    assert_equal 46_800.0, extension.due_at
    assert_operator extension.due_at, :<, 48_585.0

    now = extension.due_at
    assert_nil extension.call
    assert_predicate extension, :stopped?
    assert_nil extension.wait
    assert_equal "third", extension.deadline_at
  end

  def test_the_tools_announced_park_is_capped_and_the_granted_window_reaches_the_timer
    task = row("t1", timeout_ms: 86_400_000)
    lane = Lane.new(rows: [task])
    tools = toolset(timeout_ms: 86_400_000)
    pool = Rho::Env::Pool.new(worker_threads: 1)
    run = Rho::Env::TaskRun.new(executor: lane, pool: pool,
      toolsets: fixed(tools), log: Silent.new, clock: -> { 10.0 }, sleeper: ->(_) { nil })
    claimed = Claimed.new(task: task, claim_token: "tok", deadline_at: nil)

    deadline, deadline_at, park = run.send(:request_extension, claimed, tools.fetch("echo"))

    assert_equal 3_600_000, lane.extends.fetch(0).fetch(:timeout_ms)
    assert_in_delta 3_600.0, park, 0.1
    assert_in_delta 3_595.0, deadline, 0.1
    assert_in_delta Time.now.to_f + 3_600, Time.parse(deadline_at).to_f, 0.1
  ensure
    pool&.stop
  end

  def test_server_remaining_ms_insulates_execution_and_renewal_from_host_wall_clock_skew
    task = row("t1", timeout_ms: 30_000)
    lane = Lane.new(rows: [task])
    tools = toolset(timeout_ms: 30_000)
    pool = Rho::Env::Pool.new(worker_threads: 1)
    run = Rho::Env::TaskRun.new(executor: lane, pool: pool,
      toolsets: fixed(tools), log: Silent.new, clock: -> { 100.0 }, sleeper: ->(_) { nil })
    # Simulate an intranet Runner whose wall clock is 1 hour AHEAD of Cloud Nexus:
    # `deadline_at` is 3,570s in the past relative to local Time.now, while
    # `remaining_ms` carries Nexus's authoritative 30,000ms budget.
    skewed_claim = Claimed.new(
      task: task, claim_token: "tok",
      deadline_at: (Time.now - 3_570).utc.iso8601, remaining_ms: 30_000
    )

    assert_in_delta 30.0, run.send(:remaining_seconds, skewed_claim), 0.001
    assert_in_delta 122.5, run.send(:handler_deadline, skewed_claim), 0.001
  ensure
    pool&.stop
  end

  def test_transient_wan_errors_retry_before_clamp_while_terminal_refusals_stop_immediately
    now = 0.0
    attempts = 0
    extension = Rho::Env::DeadlineExtension.new(
      park_seconds: 60.0, deadline_at: "initial", clock: -> { now }
    ) do
      attempts += 1
      case attempts
      when 1 then Rho::Env::DeadlineExtension::Retry.new(delay: 2.0)
      when 2 then [95.0, "renewed", 60.0]
      else nil
      end
    end

    now = extension.due_at
    assert_equal 30.0, now
    assert_nil extension.call, "transient failure returns nil for this tick without stopping"
    refute_predicate extension, :stopped?, "transient WAN blip must not permanently disable renewal"
    assert_equal 32.0, extension.due_at

    now = extension.due_at
    assert_equal 95.0, extension.call
    assert_equal "renewed", extension.deadline_at
    assert_equal 62.0, extension.due_at

    now = extension.due_at
    assert_nil extension.call
    assert_predicate extension, :stopped?, "terminal refusal stops further renewals"
  end
end
