require "test_helper"

# The age-gated create-receipt cleanup primitives.
class ContentReapersTest < ActiveSupport::TestCase
  setup do
    @account = accounts(:cybros)
  end

  test "an expired create receipt is reaped for storage only" do
    inference_request = create_inference_request
    receipt = IdempotencyReceipt.create!(
      account: inference_request.account, workspace: inference_request.workspace,
      acting_user: inference_request.creating_user, host: inference_request,
      operation: "inference_request_create", idempotency_key: SecureRandom.uuid,
      request_digest: SecureRandom.hex(32)
    )
    IdempotencyReceipt.where(id: receipt.id).update_all(created_at: 25.hours.ago)

    assert_equal 1, IdempotencyReceipt.reap

    assert_not IdempotencyReceipt.exists?(id: receipt.id)
    assert InferenceRequest.exists?(id: inference_request.id),
      "reaping replay evidence never touches the work it pointed at"
  end

  test "create receipt reap is bounded and restartable" do
    inference_requests = 2.times.map { create_inference_request }
    receipts = inference_requests.map do |inference_request|
      IdempotencyReceipt.create!(
        account: inference_request.account, workspace: inference_request.workspace,
        acting_user: inference_request.creating_user, host: inference_request,
        operation: "inference_request_create", idempotency_key: SecureRandom.uuid,
        request_digest: SecureRandom.hex(32)
      )
    end
    IdempotencyReceipt.where(id: receipts.map(&:id)).update_all(created_at: 25.hours.ago)

    assert_equal 1, IdempotencyReceipt.reap(batch: 1)
    assert_equal 1, IdempotencyReceipt.where(id: receipts.map(&:id)).count
    assert_equal 1, IdempotencyReceipt.reap(batch: 1)
    assert_equal 0, IdempotencyReceipt.where(id: receipts.map(&:id)).count
    assert_equal 0, IdempotencyReceipt.reap(batch: 1)
    assert_equal 2, InferenceRequest.where(id: inference_requests.map(&:id)).count,
      "bounded receipt cleanup never collects the work it pointed at"
  end

  test "create receipt reap starts with the oldest expired acceptance" do
    newer, older = 2.times.map do
      inference_request = create_inference_request
      IdempotencyReceipt.create!(
        account: inference_request.account, workspace: inference_request.workspace,
        acting_user: inference_request.creating_user, host: inference_request,
        operation: "inference_request_create", idempotency_key: SecureRandom.uuid,
        request_digest: SecureRandom.hex(32)
      )
    end
    IdempotencyReceipt.where(id: newer.id).update_all(created_at: 25.hours.ago)
    IdempotencyReceipt.where(id: older.id).update_all(created_at: 26.hours.ago)

    assert_equal 1, IdempotencyReceipt.reap(batch: 1)

    assert IdempotencyReceipt.exists?(newer.id)
    assert_not IdempotencyReceipt.exists?(older.id),
      "the index-ordered source window starts with the oldest acceptance"
  end

  test "the create-receipt expiry scan has a matching continuation index" do
    index = IdempotencyReceipt.connection
      .indexes(:idempotency_receipts)
      .find { |candidate| candidate.name == "index_idempotency_receipts_on_created_at_and_id" }

    assert index
    assert_equal %w[created_at id], index.columns
  end

  test "create-receipt reap materializes its bounded ids before deletion" do
    inference_request = create_inference_request
    receipt = IdempotencyReceipt.create!(
      account: inference_request.account, workspace: inference_request.workspace,
      acting_user: inference_request.creating_user, host: inference_request,
      operation: "inference_request_create", idempotency_key: SecureRandom.uuid,
      request_digest: SecureRandom.hex(32)
    )
    IdempotencyReceipt.where(id: receipt.id).update_all(created_at: 25.hours.ago)

    statements = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      sql = payload[:sql].to_s
      if sql.match?(/\A(?:SELECT|DELETE).*idempotency_receipts/)
        statements << sql
      end
    end
    begin
      assert_equal 1, IdempotencyReceipt.reap(batch: 1)
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    assert_equal 2, statements.length
    assert statements.first.start_with?('SELECT "idempotency_receipts"."id"')
    assert statements.second.start_with?('DELETE FROM "idempotency_receipts"')
    assert_no_match(/SELECT.+FROM "idempotency_receipts"/, statements.second)
  end

  test "the storage reapers are wired through the consolidated hygiene job" do
    production = recurring_schedule

    assert_equal "Sweeps::HygieneJob",
      production.dig("kernel_hygiene_reap", "class")
  end

  test "a live create receipt is left alone" do
    inference_request = create_inference_request
    IdempotencyReceipt.create!(
      account: inference_request.account, workspace: inference_request.workspace,
      acting_user: inference_request.creating_user, host: inference_request,
      operation: "inference_request_create", idempotency_key: SecureRandom.uuid,
      request_digest: SecureRandom.hex(32)
    )

    assert_equal 0, IdempotencyReceipt.reap
  end

  private

    def create_inference_request
      InferenceRequest.create!(
        account: @account, workspace: workspaces(:shared), creating_user: users(:member),
        workload: "text_generation"
      )
    end
end
