require "test_helper"

class IdempotencyReceiptTest < ActiveSupport::TestCase
  test "executes once, replays matching digest, and detects mismatch across unified scopes" do
    account = accounts(:cybros)
    workspace = workspaces(:shared)
    user = users(:member)
    envelope = { "title" => "Hello" }
    digest = IdempotencyReceipt.digest_for(operation: :conversation_create, envelope: envelope)

    first = IdempotencyReceipt::Idempotent.call(
      account: account, workspace: workspace, acting_user: user,
      operation: :conversation_create, idempotency_key: "key-1", request_digest: digest
    ) do
      IdempotencyReceipt::Idempotent::Success.new(status: 201, body: { "ok" => true })
    end
    assert_equal :executed, first.outcome

    replay = IdempotencyReceipt::Idempotent.call(
      account: account, workspace: workspace, acting_user: user,
      operation: :conversation_create, idempotency_key: "key-1", request_digest: digest
    ) { flunk "must not re-execute" }
    assert_equal :replayed, replay.outcome
    assert_equal({ "ok" => true }, replay.receipt.response_body)

    other_digest = IdempotencyReceipt.digest_for(operation: :conversation_create, envelope: { "title" => "Changed" })
    mismatch = IdempotencyReceipt::Idempotent.call(
      account: account, workspace: workspace, acting_user: user,
      operation: :conversation_create, idempotency_key: "key-1", request_digest: other_digest
    ) { flunk "must not execute on mismatch" }
    assert_equal :mismatched, mismatch.outcome
  end

  test "age reaping deletes only expired receipts" do
    account = accounts(:cybros)
    workspace = workspaces(:shared)
    user = users(:member)
    digest = IdempotencyReceipt.digest_for(operation: :workspace_create, envelope: { "name" => "W" })

    stale = IdempotencyReceipt.create!(
      account: account, workspace: workspace, acting_user: user,
      operation: "workspace_create", idempotency_key: "stale", request_digest: digest,
      response_status: 201, response_body: {}
    )
    IdempotencyReceipt.where(id: stale.id).update_all(created_at: 25.hours.ago)
    fresh = IdempotencyReceipt.create!(
      account: account, workspace: workspace, acting_user: user,
      operation: "workspace_create", idempotency_key: "fresh", request_digest: digest,
      response_status: 201, response_body: {}
    )

    assert_equal 1, IdempotencyReceipt.reap
    assert_not IdempotencyReceipt.exists?(stale.id)
    assert IdempotencyReceipt.exists?(fresh.id)
  end
end
