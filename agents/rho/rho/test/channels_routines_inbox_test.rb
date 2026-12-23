require "test_helper"
require "rho/channels"
require "rho/routines"
require "rho/inbox"
require_relative "support/environment_fixtures"

class ChannelsRoutinesInboxTest < Minitest::Test
  FakeConversationRow = Data.define(
    :public_id, :workspace_public_id, :title, :metadata, :default_runner,
    :last_activity_at, :created_at, :archived, :side, :subagent, :active_turn_public_id
  ) do
    def initialize(active_turn_public_id: nil, **) = super
    def archived? = archived
    def busy? = !active_turn_public_id.nil?
    def side? = side
    def subagent? = subagent
  end

  FakeCreatedConversation = Data.define(:conversation)
  FakeTriggerIngestion = Data.define(:outcome, :trigger, :fanned_out_conversation_public_ids, :routed_conversation_public_id)
  FakeOutboxCreated = Data.define(:outbox_message, :replayed) do
    def replayed? = replayed
  end
  FakeOutboxRow = Data.define(:public_id, :channel_key, :thread_key, :purpose, :status, :body, :metadata)
  FakeScheduleRow = Data.define(:public_id, :conversation_public_id, :name, :prompt, :rule, :wake, :status, :lock_version)
  FakeSubscriptionRow = Data.define(:public_id, :source_key, :thread_key, :mode, :stopped_at)

  class FakeWorkspace
    attr_reader :created_conversations, :trigger_calls, :outbox_created, :outbox_settlements, :archived_ids
    attr_accessor :settlement_error, :conversations_rows, :schedules_rows, :claimable_outbox, :subscriptions_by_conv

    def initialize(public_id)
      @public_id = public_id
      @created_conversations = []
      @trigger_calls = []
      @outbox_created = []
      @outbox_settlements = []
      @archived_ids = []
      @conversations_rows = {}
      @schedules_rows = []
      @claimable_outbox = []
      @subscriptions_by_conv = Hash.new { |h, k| h[k] = [] }
    end

    def conversations
      ws = self
      ws_id = @public_id
      Object.new.tap do |door|
        door.define_singleton_method(:create) do |**fields|
          id = "conv-#{ws.created_conversations.length + 1}"
          row = FakeConversationRow.new(
            public_id: id, workspace_public_id: ws_id, title: fields[:title],
            metadata: fields.fetch(:metadata, {}), default_runner: fields[:default_runner_executor_public_id],
            last_activity_at: "2026-11-26T10:00:00Z", created_at: "2026-11-26T10:00:00Z",
            archived: false, side: false, subagent: false,
          )
          ws.created_conversations << fields.merge(public_id: id)
          ws.conversations_rows[id] = row
          FakeCreatedConversation.new(conversation: row)
        end
        door.define_singleton_method(:list) do |**|
          items = ws.conversations_rows.values.reject(&:archived?)
          Data.define(:items).new(items: items)
        end
        door.define_singleton_method(:archived) do |**|
          items = ws.conversations_rows.values.select(&:archived?)
          Data.define(:items).new(items: items)
        end
      end
    end

    def conversation(id)
      ws = self
      Object.new.tap do |door|
        door.define_singleton_method(:fetch) do
          ws.conversations_rows.fetch(id) { raise CybrosAgent::Api::NotFound.new("missing", code: "not_found") }
        end
        door.define_singleton_method(:archive) do
          row = ws.conversations_rows.fetch(id)
          archived = row.with(archived: true)
          ws.conversations_rows[id] = archived
          ws.archived_ids << id
          archived
        end
        door.define_singleton_method(:schedules) do
          Object.new.tap do |schedules|
            schedules.define_singleton_method(:list) do |status:, limit:|
              items = ws.schedules_rows.select { |s| s.conversation_public_id == id && s.status == status }
              Data.define(:items).new(items.first(limit))
            end
          end
        end
        door.define_singleton_method(:thread_subscriptions) do
          Data.define(:list).new(list: ws.subscriptions_by_conv[id])
        end
      end
    end

    def triggers
      ws = self
      Object.new.tap do |door|
        door.define_singleton_method(:create) do |**fields|
          ws.trigger_calls << fields
          trig = Data.define(:public_id, :source_key, :external_id, :thread_key).new(
            public_id: "trig-#{ws.trigger_calls.length}",
            source_key: fields[:source_key],
            external_id: fields[:external_id],
            thread_key: fields[:thread_key],
          )
          FakeTriggerIngestion.new(
            outcome: "stored",
            trigger: trig,
            fanned_out_conversation_public_ids: [],
            routed_conversation_public_id: fields[:router_conversation_public_id],
          )
        end
      end
    end

    def outbox_messages
      ws = self
      Object.new.tap do |door|
        door.define_singleton_method(:create) do |**fields|
          row = FakeOutboxRow.new(
            public_id: "out-#{ws.outbox_created.length + 1}",
            channel_key: fields[:channel_key],
            thread_key: fields[:thread_key],
            purpose: fields[:purpose],
            status: "pending",
            body: fields[:body],
            metadata: fields[:metadata] || {},
          )
          ws.outbox_created << fields
          FakeOutboxCreated.new(outbox_message: row, replayed: false)
        end
        door.define_singleton_method(:claim) do |**|
          ws.claimable_outbox.shift(ws.claimable_outbox.length)
        end
        door.define_singleton_method(:settle) do |id, **fields|
          raise ws.settlement_error if ws.settlement_error

          ws.outbox_settlements << [id, fields]
          FakeOutboxRow.new(public_id: id, channel_key: "ch", thread_key: "th", purpose: "result",
            status: fields[:action] == "failed" ? "pending" : fields[:action], body: "x", metadata: {})
        end
      end
    end

    attr_accessor :attention_rows

    def runs
      rows = @attention_rows || []
      Object.new.tap do |door|
        door.define_singleton_method(:list) do |kind:, attention:, order:, limit:, after:|
          raise "unexpected run query" unless [kind, attention, order] == %w[conversation any desc]

          Data.define(:items, :next_after).new(rows.first(limit), nil)
        end
      end
    end

    def schedules
      ws = self
      Object.new.tap do |door|
        door.define_singleton_method(:list) do |limit:, status: nil, **|
          rows = status ? ws.schedules_rows.select { |row| row.status == status } : ws.schedules_rows
          Data.define(:items, :next_after).new(rows.first(limit), rows.length > limit ? "next" : nil)
        end
      end
    end
  end

  def setup
    @store = RhoTest::EnvironmentFixtures::FakeStore.new
    @now = Time.utc(2026, 11, 26, 14, 0, 0)
    @ws = FakeWorkspace.new("ws-1")
    @client = Object.new.tap do |c|
      ws = @ws
      c.define_singleton_method(:workspace) { |_id| ws }
    end
    @channels = Rho::Channels.new(store: -> { @store }, clock: -> { @now })
  end

  def teardown
    Rho::Channels.registered_prefixes.each { |prefix| Rho::Channels.unregister_adapter(prefix) }
  end

  def test_reclaimed_send_after_daemon_interruption_requires_reconciliation
    message = FakeOutboxRow.new("m1", "telegram:conn-1", "thread", "result", "pending", "hello", {})
    calls = 0
    Rho::Channels.register_adapter("telegram") do |_message|
      calls += 1
      raise IOError, "interrupted after write"
    end
    @ws.claimable_outbox = [message]
    assert_raises(IOError) { @channels.drain_outbox(client: @client, workspace_public_id: "ws-1") }

    @ws.claimable_outbox = [message]
    restarted = Rho::Channels.new(store: -> { @store })
    results = restarted.drain_outbox(client: @client, workspace_public_id: "ws-1")
    assert_equal 1, calls
    assert_equal ["uncertain"], results.map { |row| row.fetch("outcome") }
    assert_equal [["m1", { action: "dropped", reason: "delivery_uncertain" }]], @ws.outbox_settlements
  end

  def test_confirmed_send_replays_only_its_settlement_after_restart
    message = FakeOutboxRow.new("m1", "telegram:conn-1", "thread", "result", "pending", "hello", {})
    calls = 0
    Rho::Channels.register_adapter("telegram") do |_msg|
      calls += 1
      :sent
    end
    @ws.claimable_outbox = [message]
    @ws.settlement_error = IOError.new("settlement connection lost")
    assert_raises(IOError) { @channels.drain_outbox(client: @client, workspace_public_id: "ws-1") }

    @ws.claimable_outbox = [message]
    @ws.settlement_error = nil
    restarted = Rho::Channels.new(store: -> { @store })
    result = restarted.drain_outbox(client: @client, workspace_public_id: "ws-1")
    assert_equal "sent", result.first.fetch("outcome")
    assert_equal 1, calls
    assert_equal [["m1", { action: "sent" }]], @ws.outbox_settlements
  end

  def test_source_mode_edit_preserves_lists_and_explicit_empty_clears_them
    source = { source_key: "git", name: "Git service" }
    @channels.upsert_source(**source, allowed_senders: ["alice"], allowed_bots: ["ci"])
    edited = @channels.upsert_source(**source, accept_mode: "auto")
    assert_equal [["alice"], ["ci"]], edited.values_at("allowed_senders", "allowed_bots")
    edited = @channels.upsert_source(**source, allowed_bots: [])
    assert_equal [["alice"], []], edited.values_at("allowed_senders", "allowed_bots")
  end

  def test_gate_distinguishes_explicit_observe_and_auto_proactive_rules
    @channels.upsert_source(source_key: "github", name: "GitHub", accept_mode: "observe", allowed_senders: ["alice"])
    @channels.create_event_routine(
      name: "CI Failure Triage", source_key: "github", pattern: "ci failed",
      instructions: "Inspect failing workflow logs.", does: "check_in",
    )

    resolve = lambda do |target|
      assert_equal "personal", target
      @channels.ensure_personal_desk(client: @client, workspace_public_id: "ws-1")
    end

    # 1. Inferred event under `observe` mode logs `would_accept` without waking Personal Desk.
    observed = @channels.ingest(
      client: @client, workspace_public_id: "ws-1",
      source_key: "github", external_id: "evt-1", thread_key: "pr-12",
      text: "CI failed on main build", actor_id: "actions-bot", actor_kind: "bot", addressed: false, &resolve
    )
    assert_equal "observed", observed.fetch("outcome")
    assert_equal ["CI Failure Triage"], observed.dig("observation", "matched_rules")
    assert_empty @ws.created_conversations
    assert_nil @ws.trigger_calls.last[:router_conversation_public_id]

    # 2. Explicit request from allowed human routes straight to Personal Desk even in `observe` mode.
    explicit = @channels.ingest(
      client: @client, workspace_public_id: "ws-1",
      source_key: "github", external_id: "evt-2", thread_key: "pr-12",
      text: "@rho please review this PR", actor_id: "alice", actor_kind: "human", addressed: true, &resolve
    )
    assert_equal "stored", explicit.fetch("outcome")
    assert_equal "explicit", explicit.fetch("strength")
    assert_equal "conv-1", explicit.fetch("routed_conversation_public_id")
    assert_equal "index", @ws.created_conversations.first.dig(:memory_context, "mode")

    # 3. Switching source to `auto` routes inferred rule matches with rule instructions attached.
    @channels.upsert_source(source_key: "github", name: "GitHub", target: "reviewer", accept_mode: "auto", allowed_senders: ["alice"])
    auto_res = @channels.ingest(
      client: @client, workspace_public_id: "ws-1",
      source_key: "github", external_id: "evt-3", thread_key: "pr-99",
      text: "CI failed on release branch", actor_id: "actions-bot", actor_kind: "bot", addressed: false,
    ) do |target|
      assert_equal "reviewer", target
      Data.define(:public_id).new("review-desk")
    end
    assert_equal "review-desk", @ws.trigger_calls.last.fetch(:router_conversation_public_id)
    assert_equal "stored", auto_res.fetch("outcome")
    assert_equal "inferred", auto_res.fetch("strength")
    assert_includes @ws.trigger_calls.last.fetch(:text), "CI Failure Triage"
  end

  def test_quiet_hours_follow_the_local_clock_and_daylight_saving
    policy = { "enabled" => true, "start" => "22:00", "end" => "08:00" }
    send_reply = -> { @channels.enqueue_reply(client: @client, workspace_public_id: "ws-1",
      channel_key: "telegram:test", thread_key: "thread", body: "Update", proactive: true) }
    @channels.update_attention_policy(quiet_hours: policy.merge("time_zone" => "Australia/Perth"))
    @now = Time.utc(2026, 11, 26, 15)
    assert_equal "quiet_hours", send_reply.call.fetch("suppressed_reason")
    @channels.update_attention_policy(quiet_hours: policy.merge("time_zone" => "America/New_York"))
    @now = Time.utc(2026, 7, 1, 2, 30)
    assert_equal "quiet_hours", send_reply.call.fetch("suppressed_reason")
    @now = Time.utc(2026, 12, 1, 2, 30)
    assert send_reply.call.fetch("queued")
    assert_raises(Rho::Channels::Error) { @channels.update_attention_policy(quiet_hours: { "time_zone" => "missing" }) }
  end

  def test_handback_requires_a_matching_trigger_in_the_requested_workspace
    router = Data.define(:public_id).new("desk")
    @channels.upsert_source(source_key: "ci", name: "CI", accept_mode: "auto")
    ingest = ->(ws, thread, event) do
      @channels.ingest(client: @client, workspace_public_id: ws, source_key: "ci",
        thread_key: thread, external_id: event, text: "follow-up", addressed: true) { router }
        .fetch("trigger").fetch(:public_id)
    end
    first = ingest.call("ws-1", "first", "event-1")
    last = ingest.call("ws-1", "second", "event-2")
    ingest.call("ws-2", "second", "event-2")
    lookup = ->(**keys) { @channels.resolve_trigger_public_id(workspace_public_id: "ws-1", **keys) }

    assert_equal first, lookup.call(external_id: "event-1")
    assert_equal last, lookup.call(trigger_public_id: "latest")
    assert_equal first, lookup.call(source_key: "ci", thread_key: "first")
    assert_nil lookup.call(source_key: "ci", thread_key: "first", external_id: "missing")
    assert_nil lookup.call(trigger_public_id: "missing")
    assert_nil lookup.call(source_key: "ci", thread_key: "missing")
    assert_nil lookup.call
  end

  def test_telegram_outbox_checks_utf16_length_before_enqueue
    body = "😀" * 2048
    reply = { client: @client, workspace_public_id: "ws-1", thread_key: "42" }
    assert @channels.enqueue_reply(**reply, channel_key: "telegram:conn", body: body).fetch("queued")
    error = assert_raises(Rho::Channels::Error) do
      @channels.enqueue_reply(**reply, channel_key: "telegram:conn", body: body + "x")
    end
    assert_match(/4096 UTF-16 units/, error.message)
    assert_equal [body], @ws.outbox_created.map { |row| row.fetch(:body) }
    assert @channels.enqueue_reply(**reply, channel_key: "another", body: body + "x").fetch("queued")
  end

  def test_outbox_respects_quiet_hours_daily_budget_and_uncertain_adapter_non_retry
    @channels.update_attention_policy(
      quiet_hours: { "enabled" => true, "start" => "22:00", "end" => "08:00", "time_zone" => "UTC" },
      daily_proactive_limit: 1,
    )

    # At 23:00 UTC (inside quiet hours), proactive result is suppressed while direct answer still queues!
    @now = Time.utc(2026, 11, 26, 23, 0, 0)
    suppressed = @channels.enqueue_reply(
      client: @client, workspace_public_id: "ws-1", channel_key: "telegram:conn-1",
      thread_key: "1001", body: "Nightly check", purpose: "result", proactive: true,
    )
    refute suppressed.fetch("queued")
    assert_equal "quiet_hours", suppressed.fetch("suppressed_reason")

    direct = @channels.enqueue_reply(
      client: @client, workspace_public_id: "ws-1", channel_key: "telegram:conn-1",
      thread_key: "1001", body: "Direct answer", purpose: "answer", proactive: false,
    )
    assert direct.fetch("queued")

    # Outside quiet hours, first proactive send succeeds and second hits daily limit of 1.
    @now = Time.utc(2026, 11, 27, 10, 0, 0)
    first_proactive = @channels.enqueue_reply(
      client: @client, workspace_public_id: "ws-1", channel_key: "telegram:conn-1",
      thread_key: "1001", body: "Morning brief", purpose: "result", proactive: true,
    )
    assert first_proactive.fetch("queued")
    capped = @channels.enqueue_reply(
      client: @client, workspace_public_id: "ws-1", channel_key: "telegram:conn-1",
      thread_key: "1001", body: "Extra ping", purpose: "result", proactive: true,
    )
    assert_equal "daily_limit_exceeded", capped.fetch("suppressed_reason")

    # Ambiguous sends get a terminal receipt, so lease expiration cannot deliver them again.
    @ws.claimable_outbox = [
      FakeOutboxRow.new("m1", "telegram:conn-1", "t1", "result", "pending", "ok", {}),
      FakeOutboxRow.new("m2", "telegram:conn-1", "t2", "result", "pending", "gone", {}),
      FakeOutboxRow.new("m3", "telegram:conn-1", "t3", "result", "pending", "net_drop", {}),
    ]
    Rho::Channels.register_adapter("telegram") do |msg|
      case msg.body
      when "ok" then :sent
      when "gone" then [:dropped, "channel_gone"]
      else :uncertain
      end
    end

    drained = @channels.drain_outbox(client: @client, workspace_public_id: "ws-1")
    assert_equal %w[sent dropped uncertain], drained.map { |r| r.fetch("outcome") }
    assert_equal [
      ["m1", { action: "sent" }],
      ["m2", { action: "dropped", reason: "channel_gone" }],
      ["m3", { action: "dropped", reason: "delivery_uncertain" }],
    ], @ws.outbox_settlements
  end

  def test_routines_unify_time_and_event_triggers_and_inbox_partitions_whose_turn
    @ws.schedules_rows = [
      FakeScheduleRow.new(
        public_id: "sched-1", conversation_public_id: "conv-auto", name: "Morning Check",
        prompt: "#{Rho::Routines::CHECK_IN_PREFIX}Check inbox", rule: { type: "daily", local_time: "09:00" },
        wake: "passive", status: "active", lock_version: 1,
      ),
    ]
    @channels.create_event_routine(
      name: "PR Watch", source_key: "github", pattern: "review_requested",
      instructions: "Inspect PR diff.", does: "act",
    )
    unified = Rho::Routines.new(channels: @channels).list(client: @client, workspace_public_id: "ws-1")
    assert_equal 2, unified.fetch("routines").length
    assert_equal "check_in", unified.fetch("time_routines").first.fetch("does")
    assert_equal "Check inbox", unified.fetch("time_routines").first.fetch("what")

    # Inbox classification, snooze wake-on-new-activity, and non-destructive complete on automated tasks:
    @ws.conversations_rows["conv-task"] = FakeConversationRow.new(
      public_id: "conv-task", workspace_public_id: "ws-1", title: "Draft quarterly memo",
      metadata: {}, default_runner: nil, last_activity_at: "2026-11-26T12:00:00Z",
      created_at: "2026-11-26T11:00:00Z", archived: false, side: false, subagent: false,
    )
    @ws.conversations_rows["conv-auto"] = FakeConversationRow.new(
      public_id: "conv-auto", workspace_public_id: "ws-1", title: "Standing PR monitor",
      metadata: {}, default_runner: "run-exec-1", last_activity_at: "2026-11-26T12:30:00Z",
      created_at: "2026-11-26T10:00:00Z", archived: false, side: false, subagent: false,
    )

    inbox = Rho::Inbox.new(store: -> { @store }, clock: -> { @now })
    initial = inbox.partition(client: @client, workspace_public_id: "ws-1")
    assert_equal %w[conv-task conv-auto].sort, initial.dig("sections", "needs_you").map { |r| r.fetch("public_id") }.sort

    @ws.conversations_rows["conv-task"] = @ws.conversations_rows.fetch("conv-task").with(active_turn_public_id: "turn-23")
    %w[awaiting_human approval_required].each do |reason|
      @ws.attention_rows = [Data.define(:public_id, :turn, :status, :attention).new("run-23",
        CybrosAgent::Api::RunTurn.new(status: "running", conversation_public_id: "conv-task"),
        "running", CybrosAgent::Api::RunAttention.new(reason: reason))]
      held = inbox.partition(client: @client, workspace_public_id: "ws-1")
      item = held.fetch("sections").fetch("needs_you").find { |row| row["public_id"] == "conv-task" }
      assert_equal ["run-23", "running", reason], item.values_at("run_public_id", "run_status", "reason")
    end
    @ws.attention_rows.clear
    resumed = inbox.partition(client: @client, workspace_public_id: "ws-1")
    assert_equal ["conv-task"], resumed.dig("sections", "running").map { |row| row.fetch("public_id") }
    @ws.conversations_rows["conv-task"] = @ws.conversations_rows.fetch("conv-task").with(active_turn_public_id: nil)

    inbox.snooze(workspace_public_id: "ws-1", conversation_public_id: "conv-task", until_at: "2026-11-26T16:00:00Z")
    after_snooze = inbox.partition(client: @client, workspace_public_id: "ws-1")
    assert_equal ["conv-task"], after_snooze.dig("sections", "snoozed").map { |r| r.fetch("public_id") }

    @ws.conversations_rows["conv-task"] = @ws.conversations_rows["conv-task"].with(last_activity_at: "2026-11-26T14:05:00Z")
    woken = inbox.partition(client: @client, workspace_public_id: "ws-1")
    assert_empty woken.dig("sections", "snoozed")
    assert_includes woken.dig("sections", "needs_you").map { |r| r.fetch("public_id") }, "conv-task"

    # Completing conv-auto (has active schedule) marks read & moves to `running` WITHOUT archiving;
    # completing conv-task (no active schedule/subscription) archives it into `done`!
    schedule = @ws.schedules_rows.first
    @ws.schedules_rows.unshift(*Array.new(100) { |i| schedule.with(public_id: "other-#{i}", conversation_public_id: "other") })
    auto_done = inbox.complete(client: @client, workspace_public_id: "ws-1", conversation_public_id: "conv-auto")
    assert_equal "returned_to_running", auto_done.fetch("outcome")
    refute_includes @ws.archived_ids, "conv-auto"

    task_done = inbox.complete(client: @client, workspace_public_id: "ws-1", conversation_public_id: "conv-task")
    assert_equal "archived", task_done.fetch("outcome")
    assert_includes @ws.archived_ids, "conv-task"

    settled = inbox.partition(client: @client, workspace_public_id: "ws-1")
    assert_equal ["conv-auto"], settled.dig("sections", "running").map { |r| r.fetch("public_id") }
    assert_equal ["conv-task"], settled.dig("sections", "done").map { |r| r.fetch("public_id") }
  end
end
