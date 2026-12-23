require "test_helper"
require_relative "../support/conversation_fixtures"

class ApiProactiveTest < Minitest::Test
  include CybrosAgentTest::ConversationFixtures

  SUBSCRIPTION = {
    "public_id" => "01900000-0000-7000-8000-000000000901",
    "conversation_public_id" => CONVERSATION_ID,
    "source_key" => "slack",
    "thread_key" => "thread:42",
    "mode" => "active",
    "stopped_at" => nil,
    "created_at" => "2026-11-25T00:00:00Z",
  }.freeze

  TRIGGER = {
    "public_id" => "01900000-0000-7000-8000-000000000902",
    "source_key" => "slack",
    "external_id" => "evt:42",
    "thread_key" => "thread:42",
    "actor_id" => "u1",
    "actor_kind" => "human",
    "addressed" => true,
    "disposition" => { "owned_by" => [CONVERSATION_ID], "context_to" => [], "handed_back" => {} },
    "created_at" => "2026-11-25T00:00:00Z",
  }.freeze

  OUTBOX = {
    "public_id" => "01900000-0000-7000-8000-000000000903",
    "conversation_public_id" => CONVERSATION_ID,
    "channel_key" => "slack",
    "thread_key" => "thread:42",
    "purpose" => "message",
    "status" => "pending",
    "body" => "Hello from agent",
    "metadata" => { "emoji" => "wave" },
    "attempts_count" => 0,
    "last_error" => nil,
    "dropped_reason" => nil,
    "next_attempt_at" => "2026-11-25T00:00:00Z",
    "sent_at" => nil,
    "dropped_at" => nil,
    "created_at" => "2026-11-25T00:00:00Z",
  }.freeze

  def test_thread_subscriptions_list_create_and_delete
    scope = chat([
      [200, {}, { "thread_subscriptions" => [SUBSCRIPTION] }],
      [201, {}, { "thread_subscription" => SUBSCRIPTION }],
      [204, {}, nil],
    ])
    listed = scope.thread_subscriptions.list
    assert_equal 1, listed.length
    assert_equal SUBSCRIPTION["public_id"], listed.first.public_id

    created = scope.thread_subscriptions.create(source_key: "slack", thread_key: "thread:42", mode: "active")
    assert_equal "active", created.mode
    assert_nil scope.thread_subscriptions.delete(created.public_id)
  end

  def test_triggers_ingest_and_handback
    ws = workspace([
      [201, {}, {
        "outcome" => "stored",
        "trigger" => TRIGGER,
        "fanned_out_conversation_public_ids" => [CONVERSATION_ID],
        "routed_conversation_public_id" => nil,
      }],
      [200, {}, { "queued" => true, "disposition" => { "owned_by" => [CONVERSATION_ID], "handed_back" => { CONVERSATION_ID => "wrong topic" } } }],
    ])
    ingested = ws.triggers.create(source_key: "slack", external_id: "evt:42", text: "Ping")
    assert_equal "stored", ingested.outcome
    assert_equal [CONVERSATION_ID], ingested.fanned_out_conversation_public_ids

    handback = ws.triggers.handback(TRIGGER["public_id"], conversation_public_id: CONVERSATION_ID, reason: "wrong topic")
    assert_equal true, handback.queued
    assert_equal({ CONVERSATION_ID => "wrong topic" }, handback.disposition["handed_back"])
  end

  def test_outbox_messages_list_create_and_settle
    ws = workspace([
      [200, {}, { "outbox_messages" => [OUTBOX] }],
      [200, {}, { "outbox_messages" => [OUTBOX] }],
      [201, {}, { "outbox_message" => OUTBOX }],
      [200, {}, { "outbox_message" => OUTBOX.merge("status" => "sent", "sent_at" => "2026-11-25T00:01:00Z") }],
    ])
    due = ws.outbox_messages.list(channel_key: "slack", limit: 10)
    assert_equal [OUTBOX["public_id"]], due.map(&:public_id)

    claimed = ws.outbox_messages.claim(channel_key: "slack", limit: 5, lease_seconds: 30)
    assert_equal [OUTBOX["public_id"]], claimed.map(&:public_id)

    created = ws.outbox_messages.create(
      channel_key: "slack", thread_key: "thread:42", body: "Hello from agent", idempotency_key: "outbox-key-1"
    )
    assert_equal OUTBOX["public_id"], created.public_id
    refute_predicate created, :replayed?

    settled = ws.outbox_messages.settle(OUTBOX["public_id"], action: "sent")
    assert_equal "sent", settled.status
  end
end
