require "test_helper"
require "test_helpers/run_lane_test_helper"

class ContentBodies::PrefixDeltaStorageTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include InvocationHarness
  include RunLaneTestHelper

  setup do
    @account = accounts(:cybros)
    @human = users(:member)
    @agent = users(:agent)
    @workspace = workspaces(:shared)
    DevModelLane.ensure_enabled!(@account)
    declare_tools!(@agent)
  end

  test "multi-round Agentic loop stores tail deltas, checkpoints at MAX_PREFIX_DEPTH, and reconstructs exact requests" do
    conversation = Conversation.create!(workspace: @workspace, creating_user: @human, answering_user: @agent)
    post_input!(conversation, acting_user: @human, text: "Audit 15 files (" + ("context " * 300) + ")")
    turn, run = materialize_loop_reply!(conversation, agent: @agent, text: nil)
    schedule_loop!(run)

    seed_body = run.tasks.find_by!(node_key: "r1").input_body
    assert_nil seed_body.prefix_body_id
    assert_operator seed_body.entries.length, :>=, 1

    # Round 1 request body links directly to the loop seed with 0 duplicated entries!
    r1_inv = ModelInvocation.find(run.tasks.find_by!(node_key: "r1").selected_model_invocation_id)
    r1_req = r1_inv.content_bodies.find_by!(role: "request")
    assert_equal seed_body.id, r1_req.prefix_body_id
    assert_equal 1, r1_req.chain_depth
    assert_equal [], r1_req.entries, "round 1 request duplicates zero bytes from the loop seed"
    assert_equal seed_body.entry_payloads, r1_req.reload.entry_payloads

    # Drive 14 tool rounds (crossing MAX_PREFIX_DEPTH = 12 so checkpoint rebase fires!)
    14.times do |idx|
      call_id = "call_#{idx}"
      run_loop_round!(run, sse_success("reading #{idx}", tool_calls: [
        { id: call_id, name: "read_file", arguments: { "path" => "lib/mod_#{idx}.rb" }.to_json },
      ]))
      tool_node = run.tasks.find_by!(tool_call_id: call_id)
      payload = "MODULE_#{idx}_" + ("x" * 2_000)
      assert_predicate Runs::Parks::Settle.call(
        node: tool_node, trusted: true, outcome: "completed", content: payload
      ), :applied?
      schedule_loop!(run)
    end

    run_loop_round!(run, sse_success("Audit complete."))
    Conversations::Turns::Converge.call(conversation_id: conversation.id, run_id: run.id)
    assert_equal "completed", turn.reload.status

    invocations = run.model_invocations.order(:id).to_a
    assert_equal 15, invocations.length

    request_bodies = invocations.map { |inv| ContentBody.find_by!(model_invocation_id: inv.id, role: "request") }

    # Rounds 2..12 store only the delta entries (much smaller than full reconstructed payloads!)
    (1..11).each do |i|
      body = request_bodies[i]
      assert_not_nil body.prefix_body_id, "round #{i + 1} should chain off previous round"
      assert_operator body.entries.length, :<=, 3, "round #{i + 1} stores only its new delta items"
      assert_operator body.entry_payloads.length, :>, body.entries.length
    end

    # Round 12 hit chain_depth == 12 (since seed=0 -> r1=1 -> ... -> r12=12), so Round 13 checkpoints!
    checkpoint = request_bodies[12]
    assert_nil checkpoint.prefix_body_id, "round 13 rebases as a self-contained checkpoint at MAX_PREFIX_DEPTH"
    assert_equal 0, checkpoint.chain_depth
    assert_equal checkpoint.entries, checkpoint.entry_payloads

    # Round 14 resumes delta chaining off the Round 13 checkpoint!
    after_checkpoint = request_bodies[13]
    assert_equal checkpoint.id, after_checkpoint.prefix_body_id
    assert_equal 1, after_checkpoint.chain_depth
    assert_operator after_checkpoint.entries.length, :<=, 3

    # Total stored JSONB bytes across the 15 request rows is drastically smaller than sum of logical bytes!
    stored_bytes = ContentBody.where(id: request_bodies.map(&:id)).pluck(Arel.sql("octet_length(entries::text)")).sum
    logical_bytes = request_bodies.sum(&:byte_size)
    assert_operator stored_bytes, :<, logical_bytes / 3,
      "bounded prefix-delta stores <33% of cumulative logical bytes (#{stored_bytes} vs #{logical_bytes})"
  end

  test "Forked branches share ancestor prefix_body_id and survive ancestor detail pruning without data loss" do
    base = Conversation.create!(workspace: @workspace, creating_user: @human, answering_user: @human)
    3.times do |n|
      post_input!(base, acting_user: @human, text: "Base question #{n}: " + ("shared history " * 150))
      post_input!(base, acting_user: @human, kind: "direct_reply", text: nil, provider_id: "dev", model_ref: "mock-text")
      Conversations::Inputs::ApplyNext.drain(conversation_id: base.id)
      attempt = ModelInvocations::AdmitQueuedWork.call.admitted.sole.attempt
      apply_via(attempt, sse_success("Base answer #{n}: " + ("shared reply " * 150)))
      Conversations::Turns::Converge.call(invocation_id: attempt.model_invocation_id)
      clear_enqueued_jobs
    end

    last_base_turn = base.turns.order(:position).last
    base_req_body = ContentBody.find_by!(
      model_invocation_id: last_base_turn.active_variant.model_invocation_id, role: "request"
    )

    # Fork 3 branches from the settled base conversation and run a new reply on each branch
    branch_req_bodies = 3.times.map do |b|
      forked = Conversations::Fork.call(Conversations::Fork::Command.new(
        conversation: base, turn_public_id: last_base_turn.public_id,
        variant_public_id: nil, acting_user: @human, title: "Branch #{b}"
      ))
      assert_predicate forked, :accepted?
      child = forked.value

      post_input!(child, acting_user: @human, text: "Branch #{b} follow-up")
      post_input!(child, acting_user: @human, kind: "direct_reply", text: nil, provider_id: "dev", model_ref: "mock-text")
      Conversations::Inputs::ApplyNext.drain(conversation_id: child.id)
      attempt = ModelInvocations::AdmitQueuedWork.call.admitted.sole.attempt
      apply_via(attempt, sse_success("Branch #{b} answer"))
      Conversations::Turns::Converge.call(invocation_id: attempt.model_invocation_id)
      clear_enqueued_jobs

      ContentBody.find_by!(model_invocation_id: attempt.model_invocation_id, role: "request")
    end

    expected_payloads = branch_req_bodies.map(&:entry_payloads)
    branch_req_bodies.each do |branch_body|
      assert_equal base_req_body.id, branch_body.prefix_body_id,
        "each forked branch chains off the shared ancestor turn's request body"
      assert_equal 2, branch_body.entries.length,
        "each forked branch stores only [last_base_assistant, branch_user] in entries"
    end

    # Simulate pruning / draining the ancestor invocation: surviving fork children auto-promote cleanly!
    ModelInvocations::DrainSettled.call(ModelInvocation.where(id: last_base_turn.active_variant.model_invocation_id))
    assert_not ContentBody.exists?(base_req_body.id)

    branch_req_bodies.each_with_index do |branch_body, idx|
      branch_body.reload
      assert_nil branch_body.prefix_body_id, "surviving fork child promoted to standalone checkpoint"
      assert_equal expected_payloads[idx], branch_body.entry_payloads,
        "zero prompt entries lost when ancestor details are pruned"
    end
  end

  test "slice-chain reuses middle history across leading cache-miss mutations, sliding-window evictions, and total misses" do
    conversation = Conversation.create!(workspace: @workspace, creating_user: @human, answering_user: @human)
    selection = DevModelLane.selection(workload: "text_generation", account: @account)
    make_inv_body = lambda do |entries, prefix_source:|
      inv = ModelInvocation.create_for_selection(
        selection: selection, conversation: conversation, creating_user: @human,
        internal_creation_key: SecureRandom.uuid
      )
      res = ContentBodies::Replace.call(
        owner: inv, role: "request", entries: entries, seal: true, prefix_source: prefix_source
      )
      assert_predicate res, :accepted?
      res.body
    end

    shared_middle = Array.new(20) do |i|
      { "role" => (i.even? ? "user" : "assistant"), "parts" => [{ "type" => "text", "text" => "msg_#{i}_" + ("m" * 2_000) }] }
    end

    # Initial snapshot
    r0_entries = [{ "role" => "system", "parts" => [{ "type" => "text", "text" => "sys_v0" }] }] + shared_middle
    b0 = make_inv_body.call(r0_entries, prefix_source: nil)
    assert_nil b0.prefix_body_id

    # Miss Type 1: leading system + memory blocks mutate at index 0..1, middle 20 messages unchanged + 1 new tail!
    r1_entries = [
      { "role" => "system", "parts" => [{ "type" => "text", "text" => "sys_v1_mutated" }] },
      { "role" => "user", "parts" => [{ "type" => "text", "text" => "memory_v1_mutated" }] },
      *shared_middle,
      { "role" => "user", "parts" => [{ "type" => "text", "text" => "tail_1" }] },
    ]
    b1 = make_inv_body.call(r1_entries, prefix_source: b0)
    assert_equal b0.id, b1.prefix_body_id
    assert_equal 1, b1.prefix_offset
    assert_equal 20, b1.prefix_length
    assert_equal 2, b1.head_entries.length
    assert_equal 1, b1.entries.length
    assert_equal r1_entries, b1.reload.entry_payloads

    # Miss Type 2: sliding-window eviction drops oldest 4 messages from front of shared_middle + appends 2 at tail!
    r2_entries = [
      { "role" => "system", "parts" => [{ "type" => "text", "text" => "sys_v2_mutated" }] },
      *shared_middle.drop(4),
      { "role" => "user", "parts" => [{ "type" => "text", "text" => "tail_1" }] },
      { "role" => "assistant", "parts" => [{ "type" => "text", "text" => "tail_2" }] },
    ]
    b2 = make_inv_body.call(r2_entries, prefix_source: b1)
    assert_equal b1.id, b2.prefix_body_id
    assert_equal 6, b2.prefix_offset
    assert_equal 17, b2.prefix_length
    assert_equal 1, b2.head_entries.length
    assert_equal 1, b2.entries.length
    assert_equal r2_entries, b2.reload.entry_payloads

    # Miss Type 3: 100% zero-overlap adversarial replacement cleanly falls back to standalone checkpoint!
    r3_entries = Array.new(10) do |i|
      { "role" => "user", "parts" => [{ "type" => "text", "text" => "completely_different_#{i}" }] }
    end
    b3 = make_inv_body.call(r3_entries, prefix_source: b2)
    assert_nil b3.prefix_body_id
    assert_equal 0, b3.chain_depth
    assert_equal r3_entries, b3.reload.entry_payloads

    # 1M-Token (~3.9 MiB) multi-message context seals cleanly under composed_body_bound (8 MiB)
    # while individual entries remain capped at snapshot_bound (1 MiB)!
    entries_1m = Array.new(96) do |i|
      { "role" => (i.even? ? "user" : "assistant"), "parts" => [{ "type" => "text", "text" => "tok_#{i}_" + ("z" * 40_000) }] }
    end
    b_1m_root = make_inv_body.call(entries_1m, prefix_source: nil)
    assert_operator b_1m_root.byte_size, :>, 3_800_000
    b_1m_mut = make_inv_body.call(
      [{ "role" => "system", "parts" => [{ "type" => "text", "text" => "mutated_1m_sys" }] }] + entries_1m.drop(1) +
        [{ "role" => "user", "parts" => [{ "type" => "text", "text" => "1m_followup" }] }],
      prefix_source: b_1m_root
    )
    assert_equal b_1m_root.id, b_1m_mut.prefix_body_id
    assert_equal 1, b_1m_mut.prefix_offset
    assert_equal 95, b_1m_mut.prefix_length
    assert_equal 97, b_1m_mut.reload.entry_payloads.length
  end
end
