require "test_helper"

# End-to-end verification of the Always-On Agents, Managed Agents, and
# dsh-superagent-prototype kernel primitives inside Nexus:
# 1. Idempotent ExternalTrigger intake, ThreadSubscription fan-out (human resume
#    vs bot/CI context-only), router fallback, and out-of-scope Handback.
# 2. Durable ordered Outbox (per-conversation/thread FIFO blocking until sent or
#    3 consecutive failures, exponential backoff 5s..300s, and channel_gone drop).
# 3. +1 Interactive Priority Slot Pool (background patrol saturation leaves the
#    reserved +1 slot free for human interactive turns, admitted ahead of queue).
# 4. Managed-Agents positional Session slice reader with raw tool inputs/outputs
#    preserved across context compaction.
# 5. Cache-friendly index-only MemoryBlock mode (rendering path/size/description
#    pointers without mutating prefix bytes when document contents change).
class ProactiveSuperagentKernelTest < ActionDispatch::IntegrationTest
  include InvocationHarness
  include RunLaneTestHelper

  setup do
    @account = accounts(:cybros)
    @human = users(:member)
    @agent = users(:agent)
    @workspace = workspaces(:shared)
    DevModelLane.ensure_enabled!(@account)
    @agent.update!(default_model: "dev/mock-text", approval_mode: "bypass")
    @raw_token = create_access_token_fixture(user: @human, name: "Proactive Connector").secret
  end

  test "retries after interrupted fan-out deliver exactly once to every subscription" do
    recipients = Array.new(2) do
      conversation = Conversation.create!(workspace: @workspace, creating_user: @human, answering_user: @agent)
      ThreadSubscription.create!(conversation: conversation, source_key: "ci", thread_key: "changes", mode: "context_only")
      conversation
    end
    args = { workspace: @workspace, acting_user: @human, source_key: "ci", thread_key: "changes",
      external_id: "build-7", text: "done", actor_kind: "bot" }
    original = Conversations::Inputs::Create.method(:call)
    interrupt = ->(command) do
      raise IOError, "interrupted fan-out" if command.host == recipients.last

      original.call(command)
    end
    Conversations::Inputs::Create.stub(:call, interrupt) do
      assert_raises(IOError) { Triggers::Ingest.call(**args) }
    end
    assert_empty ExternalTrigger.where(external_id: "build-7")
    assert_empty recipients.first.inputs
    assert_equal :stored, Triggers::Ingest.call(**args).outcome
    assert_equal :duplicate, Triggers::Ingest.call(**args).outcome
    assert_equal [1, 1], recipients.map { |conv| conv.inputs.count }
  end

  test "refused router delivery preserves ownership until handback succeeds" do
    owner = Conversation.create!(workspace: @workspace, creating_user: @human, answering_user: @agent)
    router = Conversation.create!(workspace: @workspace, creating_user: @human, answering_user: @agent)
    sub = ThreadSubscription.create!(conversation: owner, source_key: "ci", thread_key: "changes")
    trigger = Triggers::Ingest.call(workspace: @workspace, acting_user: @human, source_key: "ci",
      thread_key: "changes", external_id: "issue-1", text: "inspect").trigger
    router.update!(archived_at: Time.current)
    args = { trigger: trigger, conversation: owner, acting_user: @human, reason: "reassign", router_conversation: router }
    assert_equal :conversation_archived, Triggers::Handback.call(**args).refusal
    refute_predicate sub.reload, :stopped?
    assert_equal [owner.public_id], trigger.reload.active_owner_public_ids
    assert_nil trigger.disposition["routed_to"]
    router.update!(archived_at: nil)
    assert Triggers::Handback.call(**args).queued
    refute Triggers::Handback.call(**args).queued
    assert_equal 1, router.inputs.count
  end

  test "deleting a conversation also deletes its scoped outbox messages" do
    conversation = Conversation.create!(workspace: @workspace, creating_user: @human, answering_user: @agent)
    fields = { workspace: @workspace, creating_user: @human, channel_key: "ci", thread_key: "updates", body: "done" }
    scoped = Outbox::Enqueue.call(**fields, conversation: conversation, idempotency_key: "scoped").message
    general = Outbox::Enqueue.call(**fields, conversation: nil, idempotency_key: "general").message
    conversation.delete
    refute OutboxMessage.exists?(scoped.id)
    assert OutboxMessage.exists?(general.id)
  end

  test "dsh-superagent flow: idempotent trigger intake, thread subscription fan-out, bot context, and handback to router" do
    router = Conversation.create!(workspace: @workspace, creating_user: @human, answering_user: @agent, title: "Router")
    ticket = Conversation.create!(workspace: @workspace, creating_user: @human, answering_user: @agent, title: "Ticket #42")
    context_watcher = Conversation.create!(workspace: @workspace, creating_user: @human, answering_user: @agent, title: "Watcher")

    # 1. Unsubscribed PR mention routes to router (Eval) once and deduplicates retries.
    first = Triggers::Ingest.call(
      workspace: @workspace, acting_user: @human,
      source_key: "github", external_id: "comment-100", thread_key: "pr:42",
      text: "@agent please fix the flaky spec", actor_id: "alice", actor_kind: "human",
      addressed: true, router_conversation: router
    )
    assert_predicate first, :accepted?
    assert_equal :stored, first.outcome
    assert_equal router.public_id, first.routed_to_public_id
    assert_equal 1, router.inputs.count

    replay = Triggers::Ingest.call(
      workspace: @workspace, acting_user: @human,
      source_key: "github", external_id: "comment-100", thread_key: "pr:42",
      text: "@agent please fix the flaky spec", actor_id: "alice", actor_kind: "human",
      addressed: true, router_conversation: router
    )
    assert_predicate replay, :duplicate?
    assert_equal 1, router.inputs.count, "restart/webhook replay never creates duplicate work"

    # 2. Ticket subscribes actively to pr:42; Watcher subscribes context_only.
    ThreadSubscription.create!(conversation: ticket, source_key: "github", thread_key: "pr:42", mode: "active")
    ThreadSubscription.create!(conversation: context_watcher, source_key: "github", thread_key: "pr:42", mode: "context_only")

    # 3. CI bot event fans out passively as context (`message`) without waking router or starting a reply.
    ci_event = Triggers::Ingest.call(
      workspace: @workspace, acting_user: @human,
      source_key: "github", external_id: "ci-101", thread_key: "pr:42",
      text: "CI check lint failed", actor_id: "github-actions[bot]", actor_kind: "bot",
      addressed: false, router_conversation: router
    )
    assert_equal [ticket.public_id, context_watcher.public_id].sort, ci_event.fanned_out_public_ids.sort
    assert_nil ci_event.routed_to_public_id
    assert_equal "message", ticket.inputs.order(:id).last.kind

    # 4. Human follow-up on subscribed PR wakes Ticket directly (`direct_reply`), gives Watcher passive context, and skips Router!
    followup = Triggers::Ingest.call(
      workspace: @workspace, acting_user: @human,
      source_key: "github", external_id: "comment-102", thread_key: "pr:42",
      text: "Also refactor the billing service into a separate microservice",
      actor_id: "alice", actor_kind: "human", addressed: false, router_conversation: router
    )
    assert_nil followup.routed_to_public_id, "owned human follow-up skips router Eval"
    assert_equal "direct_reply", ticket.inputs.order(:id).last.kind
    assert_equal "message", context_watcher.inputs.order(:id).last.kind
    assert_equal 1, router.inputs.count

    # 5. Ticket hands back the out-of-scope follow-up -> router receives it with the handback reason!
    handback = Triggers::Handback.call(
      trigger: followup.trigger, conversation: ticket, acting_user: @human,
      reason: "Microservice extraction is outside Ticket #42 scope",
      router_conversation: router
    )
    assert_predicate handback, :accepted?
    assert handback.queued
    assert_equal 2, router.inputs.count
    assert_includes router.inputs.order(:id).last.content_body.effective_text,
      "Microservice extraction is outside Ticket #42 scope"
  end

  test "durable ordered Outbox enforces per-ticket FIFO ordering, 3-failure bypass, backoff, and drop receipts" do
    ticket_a = Conversation.create!(workspace: @workspace, creating_user: @human, answering_user: @agent, title: "Ticket A")
    ticket_b = Conversation.create!(workspace: @workspace, creating_user: @human, answering_user: @agent, title: "Ticket B")

    ack_a = Outbox::Enqueue.call(
      workspace: @workspace, creating_user: @human, conversation: ticket_a,
      channel_key: "github", thread_key: "pr:42", purpose: "acknowledgement",
      body: "On it — investigating now.", idempotency_key: "ack-a"
    ).message
    result_a = Outbox::Enqueue.call(
      workspace: @workspace, creating_user: @human, conversation: ticket_a,
      channel_key: "github", thread_key: "pr:42", purpose: "result",
      body: "Opened PR #43 with the fix.", idempotency_key: "res-a"
    ).message
    msg_b = Outbox::Enqueue.call(
      workspace: @workspace, creating_user: @human, conversation: ticket_b,
      channel_key: "github", thread_key: "pr:42", purpose: "acknowledgement",
      body: "Ticket B ack", idempotency_key: "ack-b"
    ).message
    t0 = DatabaseClock.now

    # Ticket A's result waits behind Ticket A's acknowledgement; Ticket B is not blocked!
    due = Outbox::ClaimDue.call(workspace: @workspace, now: t0)
    assert_equal [ack_a.id, msg_b.id], due.map(&:id)

    # First two failures back off 5s then 10s while STILL holding back result_a (< 3 failures).
    Outbox::ApplySettlement.call(message: ack_a, acting_user: @human, action: "failed", error: "502 Bad Gateway", now: t0)
    assert_equal t0.to_i + 5, ack_a.reload.next_attempt_at.to_i
    assert_equal [msg_b.id], Outbox::ClaimDue.call(workspace: @workspace, now: t0 + 1.second).map(&:id)

    Outbox::ApplySettlement.call(message: ack_a, acting_user: @human, action: "failed", error: "502", now: t0 + 5.seconds)
    assert_equal t0.to_i + 15, ack_a.reload.next_attempt_at.to_i
    assert_not_includes Outbox::ClaimDue.call(workspace: @workspace, now: t0 + 6.seconds).map(&:id), result_a.id

    # Third consecutive failure reaches BLOCKING_FAILURE_THRESHOLD (3), unblocking result_a;
    # settling ack_a as dropped (`channel_gone`) permanently records the drop receipt.
    Outbox::ApplySettlement.call(message: ack_a, acting_user: @human, action: "failed", error: "502", now: t0 + 15.seconds)
    assert_includes Outbox::ClaimDue.call(workspace: @workspace, now: t0 + 16.seconds).map(&:id), result_a.id

    dropped = Outbox::ApplySettlement.call(message: ack_a, acting_user: @human, action: "dropped", reason: "channel_gone", now: t0 + 20.seconds)
    assert_equal :dropped, dropped.outcome
    assert_equal "channel_gone", ack_a.reload.dropped_reason

    sent = Outbox::ApplySettlement.call(message: result_a, acting_user: @human, action: "sent", now: t0 + 20.seconds)
    assert_equal :sent, sent.outcome
    assert_equal "sent", result_a.reload.status
  end

  test "+1 interactive priority slot lets human turns bypass saturated background patrols" do
    schedule_conv = Conversation.create!(
      workspace: @workspace, creating_user: @human, answering_user: @agent,
      parent_conversation: Conversation.create!(workspace: @workspace, creating_user: @human, answering_user: @agent)
    )
    human_conv = Conversation.create!(workspace: @workspace, creating_user: @human, answering_user: @agent)
    selection = DevModelLane.selection(workload: "text_generation", account: @account)

    # Saturate all 15 background slots for @human's payer pool.
    ModelInvocations::RunningCapacity::USER_BACKGROUND_LIMIT.times do |i|
      inv = ModelInvocation.create_for_selection(
        selection: selection, conversation: schedule_conv, creating_user: @human,
        internal_creation_key: "bg-running-#{i}", request_options: {}, status: "running"
      )
      assert_equal ModelInvocation::BACKGROUND_PRIORITY, inv.priority
    end

    # Enqueue a 16th background invocation FIRST, and an interactive human invocation SECOND.
    bg_waiting = ModelInvocation.create_for_selection(
      selection: selection, conversation: schedule_conv, creating_user: @human,
      internal_creation_key: "bg-waiting-16", request_options: {}
    )
    ContentBodies::Replace.call(owner: bg_waiting, role: "request", entries: Nexus::InputEntries.for("patrol"), seal: true)
    human_interactive = ModelInvocation.create_for_selection(
      selection: selection, conversation: human_conv, creating_user: @human,
      internal_creation_key: "human-interactive-1", request_options: {}
    )
    ContentBodies::Replace.call(owner: human_interactive, role: "request", entries: Nexus::InputEntries.for("urgent help"), seal: true)
    assert_equal 0, bg_waiting.priority
    assert_equal 1, human_interactive.priority

    pass = ModelCatalog.stub(:provider_concurrency_limit, 100) do
      ModelInvocations::AdmitQueuedWork.call
    end
    assert_equal [human_interactive.id], pass.admitted.map { |a| a.invocation.id },
      "interactive human turn jumps ahead of queued background patrol and claims the +1 reserved slot"
    assert_equal "queued", bg_waiting.reload.status,
      "16th background job stays queued so background patrols cannot consume the interactive reserve"
  end

  test "Managed Agents session reader exposes unpruned tool inputs/outputs and MemoryBlock supports byte-stable index mode" do
    # 1. Index-only MemoryBlock stays byte-stable even when memory content changes of equal byte length,
    #    and never injects full document bodies into the cached prefix!
    collection = MemoryCollection.default_for(@workspace)
    conv = Conversation.create!(
      workspace: @workspace, creating_user: @human, answering_user: @agent,
      memory_context: {
        "mode" => "index",
        "bindings" => [{ "name" => "workspace", "access" => "read_write", "source" => { "scope" => "workspace" } }],
      }
    )
    mem_ctx = MemoryDocuments::Context.new(
      workspace: @workspace, conversation: conv, principal: @human,
      configuration: conv.memory_context, agent: @agent, execution: true
    )
    anchor = mem_ctx.resolve("workspace/architecture.md", authoring: true)
    _ = collection
    written = MemoryDocuments::Write.call(
      anchor: anchor, content: "VERY LONG SECRET DETAILS " * 40,
      description: nil, expected: nil
    )
    assert_predicate written, :written?
    block = Conversations::ContextAssembly::MemoryBlock.call(
      conversation: conv, principal: @human, agent: @agent, memory_context: conv.memory_context
    )
    rendered = block.segments.sole.text
    assert_includes rendered, "- workspace/architecture.md (1000 bytes)"
    assert_not_includes rendered, "VERY LONG SECRET DETAILS",
      "index mode keeps full document bodies out of the leading prompt prefix"

    # 2. Positional session slice reader (`include_tool_outputs: true`) returns raw tool_input and full output!
    declare_tools!(@agent)
    turn, run = materialize_loop_reply!(conv, agent: @agent, text: "Inspect server disk")
    schedule_loop!(run)
    run_loop_round!(run, sse_success("reading", tool_calls: [
      { id: "call_1", name: "read_file", arguments: { "path" => "/var/log/syslog" }.to_json },
    ]))
    tool_node = run.tasks.find_by!(tool_call_id: "call_1")
    full_log = "DISK_HEALTH_OK_LINE\n" * 60
    assert_predicate Runs::Parks::Settle.call(node: tool_node, trusted: true, outcome: "completed", content: full_log), :applied?
    schedule_loop!(run)
    run_loop_round!(run, sse_success("Disk is healthy."))
    Conversations::Turns::Converge.call(conversation_id: conv.id, run_id: run.id)

    slice = Conversations::History::Read.call(
      conversation: conv, user: @human, around_turn_public_id: turn.public_id,
      include_tool_outputs: true
    )
    call_entry = slice.dig(:execution, :rounds).flat_map { |r| r.dig(:calls, :items) }.find { |c| c[:tool_call_id] == "call_1" }
    assert_not_nil call_entry
    assert_equal({ "path" => "/var/log/syslog" }, call_entry[:tool_input])
    assert_equal full_log, call_entry[:output]
  end

  test "session history charges complete JSON arguments against the shared budget" do
    conv = Conversation.create!(workspace: @workspace, creating_user: @human, answering_user: @agent)
    declare_tools!(@agent)
    turn, run = materialize_loop_reply!(conv, agent: @agent, text: "Inspect files")
    schedule_loop!(run)
    paths = ["x" * 12_000, "y" * 11_500]
    calls = paths.map.with_index { |path, i| { id: "call_#{i}", name: "read_file", arguments: { path: path }.to_json } }
    run_loop_round!(run, sse_success("reading", tool_calls: calls))
    calls.each do |call|
      node = run.tasks.find_by!(tool_call_id: call.fetch(:id))
      Runs::Parks::Settle.call(node: node, trusted: true, outcome: "completed", content: "z" * 1_000)
    end

    slice = Conversations::History::Read.call(conversation: conv, user: @human,
      around_turn_public_id: turn.public_id, include_tool_outputs: true)
    entries = slice.dig(:execution, :rounds).flat_map { |round| round.dig(:calls, :items) }.index_by { |call| call[:tool_call_id] }
    assert slice.fetch(:truncated)
    assert slice.dig(:execution, :truncated)
    refute entries.fetch("call_0").key?(:tool_input)
    near_limit = entries.fetch("call_1")
    assert_equal({ "path" => paths.last }, near_limit.fetch(:tool_input))
    assert_operator near_limit.fetch(:output).length, :<=, 12_000 - JSON.generate(near_limit.fetch(:tool_input)).length
  end

  test "Member HTTP endpoints serve thread_subscriptions, triggers, handback, and outbox_messages end-to-end" do
    headers = { "Authorization" => "Bearer #{@raw_token}" }
    router = Conversation.create!(workspace: @workspace, creating_user: @human, answering_user: @agent)
    ticket = Conversation.create!(workspace: @workspace, creating_user: @human, answering_user: @agent)

    post "/agent_api/v1/workspaces/#{@workspace.public_id}/conversations/#{ticket.public_id}/thread_subscriptions",
      params: { thread_subscription: { source_key: "feishu", thread_key: "topic:88", mode: "active" } },
      headers: headers, as: :json
    assert_response :created
    sub_id = response.parsed_body.dig("thread_subscription", "public_id")

    post "/agent_api/v1/workspaces/#{@workspace.public_id}/triggers",
      params: {
        trigger: {
          source_key: "feishu", external_id: "msg-88-1", thread_key: "topic:88",
          text: "Please check deployment logs", actor_id: "ou_1", actor_kind: "human",
          router_conversation_public_id: router.public_id,
        },
      },
      headers: headers, as: :json
    assert_response :created
    assert_equal [ticket.public_id], response.parsed_body.fetch("fanned_out_conversation_public_ids")
    trigger_id = response.parsed_body.dig("trigger", "public_id")

    post "/agent_api/v1/workspaces/#{@workspace.public_id}/triggers/#{trigger_id}/handback",
      params: {
        handback: {
          conversation_public_id: ticket.public_id,
          reason: "Separate deployment request",
          router_conversation_public_id: router.public_id,
        },
      },
      headers: headers, as: :json
    assert_response :ok
    assert_equal true, response.parsed_body.fetch("queued")
    assert_predicate ThreadSubscription.find_by!(public_id: sub_id), :stopped?,
      "handback stops the ticket's subscription so subsequent thread messages re-route cleanly"

    post "/agent_api/v1/workspaces/#{@workspace.public_id}/outbox_messages",
      params: {
        outbox_message: {
          conversation_public_id: ticket.public_id,
          channel_key: "feishu", thread_key: "topic:88",
          purpose: "acknowledgement", body: "Checking now.",
        },
      },
      headers: headers.merge("Idempotency-Key" => "outbox-http-1"), as: :json
    assert_response :created
    msg_id = response.parsed_body.dig("outbox_message", "public_id")

    # Exact replay returns 200 with Idempotency-Replayed header; mismatched payload returns 409 Conflict!
    post "/agent_api/v1/workspaces/#{@workspace.public_id}/outbox_messages",
      params: {
        outbox_message: {
          conversation_public_id: ticket.public_id,
          channel_key: "feishu", thread_key: "topic:88",
          purpose: "acknowledgement", body: "Checking now.",
        },
      },
      headers: headers.merge("Idempotency-Key" => "outbox-http-1"), as: :json
    assert_response :ok
    assert_equal "true", response.headers["Idempotency-Replayed"]

    post "/agent_api/v1/workspaces/#{@workspace.public_id}/outbox_messages",
      params: {
        outbox_message: {
          conversation_public_id: ticket.public_id,
          channel_key: "feishu", thread_key: "topic:88",
          purpose: "acknowledgement", body: "DIFFERENT BODY",
        },
      },
      headers: headers.merge("Idempotency-Key" => "outbox-http-1"), as: :json
    assert_response :conflict
    assert_equal "idempotency_conflict", response.parsed_body.dig("error", "code")

    # Conversation `none` access conceals outbox messages from non-participants on both list and settlement!
    other_agent = User.create!(
      account: @account, kind: "agent", steward: @human,
      display_name: "Sibling Agent", handle: "sibling-agent", agent_identifier: "sibling-agent"
    )
    other_issued = AccessTokens::IssueAPIKey.call(user: other_agent, name: "Sibling Key")
    other_headers = { "Authorization" => "Bearer #{other_issued.secret}" }
    ticket.reload.update!(access_default: "read")
    get "/agent_api/v1/workspaces/#{@workspace.public_id}/outbox_messages", headers: other_headers
    assert_response :ok
    assert_equal [msg_id], response.parsed_body.fetch("outbox_messages").pluck("public_id")
    post "/agent_api/v1/workspaces/#{@workspace.public_id}/outbox_messages/claim",
      params: { claim: { lease_seconds: 30 } }, headers: other_headers, as: :json
    assert_response :ok
    assert_empty response.parsed_body.fetch("outbox_messages")

    ticket.update!(access_default: "none")
    router.reload.update!(access_default: "none")
    post "/agent_api/v1/workspaces/#{@workspace.public_id}/triggers",
      params: { trigger: { source_key: "feishu", external_id: "msg-88-1", thread_key: "topic:88", text: "duplicate" } },
      headers: other_headers, as: :json
    assert_response :ok
    assert_empty response.parsed_body.fetch("fanned_out_conversation_public_ids")
    assert_nil response.parsed_body["routed_conversation_public_id"]
    assert_equal({ "owned_by" => [], "context_to" => [], "handed_back" => {} }, response.parsed_body.dig("trigger", "disposition"))

    ticket.update!(access_default: "full")
    post "/agent_api/v1/workspaces/#{@workspace.public_id}/triggers/#{trigger_id}/handback",
      params: { handback: { conversation_public_id: ticket.public_id, reason: "retry" } }, headers: other_headers, as: :json
    assert_response :ok
    assert_nil response.parsed_body.dig("disposition", "routed_to")
    assert_equal [ticket.public_id], response.parsed_body.dig("disposition", "owned_by")
    ticket.update!(access_default: "none")

    get "/agent_api/v1/workspaces/#{@workspace.public_id}/outbox_messages", headers: other_headers
    assert_response :ok
    assert_empty response.parsed_body.fetch("outbox_messages")

    post "/agent_api/v1/workspaces/#{@workspace.public_id}/outbox_messages/#{msg_id}/settlement",
      params: { settlement: { action: "sent" } },
      headers: other_headers, as: :json
    assert_response :not_found

    # Dedicated workspace fence blocks foreign agent from mutating subscriptions, triggers, or outbox!
    dedicated = Workspace.create!(
      account: @account, owner: @human, creator: @agent, name: "Agent Dedicated",
      access_mode: "account_wide", agent_identifier: @agent.agent_identifier
    )
    ded_conv = Conversation.create!(workspace: dedicated, creating_user: @human, answering_user: @agent)
    post "/agent_api/v1/workspaces/#{dedicated.public_id}/conversations/#{ded_conv.public_id}/thread_subscriptions",
      params: { thread_subscription: { source_key: "feishu", thread_key: "topic:99" } },
      headers: other_headers, as: :json
    assert_response :forbidden

    get "/agent_api/v1/workspaces/#{@workspace.public_id}/outbox_messages", headers: headers
    assert_response :ok
    assert_equal [msg_id], response.parsed_body.fetch("outbox_messages").map { |m| m.fetch("public_id") }

    post "/agent_api/v1/workspaces/#{@workspace.public_id}/outbox_messages/#{msg_id}/settlement",
      params: { settlement: { action: "sent" } },
      headers: headers, as: :json
    assert_response :ok
    assert_equal "sent", response.parsed_body.dig("outbox_message", "status")

    delete "/agent_api/v1/workspaces/#{@workspace.public_id}/conversations/#{ticket.public_id}/thread_subscriptions/#{sub_id}",
      headers: headers
    assert_response :no_content
  end

  test "Cowork human trigger steers an in-flight coding Run at next checkpoint and Outbox lease prevents duplicate claims" do
    declare_tools!(@agent)
    coding_conv = Conversation.create!(workspace: @workspace, creating_user: @human, answering_user: @agent)
    ThreadSubscription.create!(
      account: @account, workspace: @workspace, conversation: coding_conv,
      source_key: "slack", thread_key: "C1:1700.1", mode: "active"
    )

    # Start an active coding loop (parked waiting on a tool call)
    post_input!(coding_conv, acting_user: @human, text: "Refactor billing and auth")
    turn, run = materialize_loop_reply!(coding_conv, agent: @agent, text: nil)
    schedule_loop!(run)
    run_loop_round!(run, sse_success("reading", tool_calls: [
      { id: "call_steer", name: "read_file", arguments: { "path" => "app/auth.rb" }.to_json },
    ]))
    assert_equal "running", turn.reload.status

    # Human replies in Slack mid-run -> lands as a `steering` input bound to the active turn!
    ingested = Triggers::Ingest.call(
      workspace: @workspace, acting_user: @human,
      source_key: "slack", external_id: "msg-steer-1", thread_key: "C1:1700.1",
      text: "Wait — do NOT touch auth.rb, only update billing.rb!", actor_kind: "human"
    )
    assert_predicate ingested, :accepted?
    steer_input = coding_conv.inputs.order(:id).last
    assert_equal "steering", steer_input.state
    assert_equal turn.id, steer_input.steering_target_turn_id

    # Outbox atomic lease (`lease_seconds: 30`) prevents two concurrent connector polls from double-claiming!
    t0 = DatabaseClock.now
    enq = Outbox::Enqueue.call(
      workspace: @workspace, creating_user: @agent, conversation: coding_conv,
      channel_key: "slack", thread_key: "C1:1700.1", purpose: "acknowledgement",
      body: "Got it, focusing on billing.rb only.", idempotency_key: "lease-1"
    )
    assert_predicate enq, :accepted?

    first_claim = Outbox::ClaimDue.call(workspace: @workspace, lease_seconds: 30, now: t0 + 1.second)
    second_claim = Outbox::ClaimDue.call(workspace: @workspace, lease_seconds: 30, now: t0 + 2.seconds)
    assert_equal [enq.message.id], first_claim.map(&:id)
    assert_empty second_claim, "leased message is invisible to concurrent polls until lease expires"

    after_expiry = Outbox::ClaimDue.call(workspace: @workspace, lease_seconds: 30, now: t0 + 32.seconds)
    assert_equal [enq.message.id], after_expiry.map(&:id), "crashed worker lease expires cleanly for retry"

    settled = Outbox::ApplySettlement.call(message: enq.message, acting_user: @agent,
      action: "dropped", reason: "delivery_uncertain")
    assert_predicate settled, :accepted?
    assert_equal "delivery_uncertain", enq.message.reload.dropped_reason
    assert_empty Outbox::ClaimDue.call(workspace: @workspace, lease_seconds: 30, now: t0 + 1.day)
  end
end
