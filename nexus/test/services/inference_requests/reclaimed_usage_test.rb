require "test_helper"

class InferenceRequests::ReclaimedUsageTest < ActiveJob::TestCase
  include InvocationHarness

  setup do
    @account = accounts(:cybros)
    @human = users(:member)
    @workspace = workspaces(:shared)
    @billing_key = "reclaimed-#{SecureRandom.hex(6)}"
    Accounts::ConfigureCostUnit.call(account: @account, cost_unit: "USD")
    DevModelLane.ensure_enabled!(@account)
  end

  test "retry receipts survive and roll up exactly once after their InferenceRequest is physically reclaimed" do
    inference_request = create_inference_request
    invocation = inference_request.model_invocation
    first = admit(invocation)

    transient = json_response(
      503, { "error" => { "message" => "overloaded" } }, headers: { "retry-after" => "0" }
    )
    assert_predicate execute(first, transient), :requeued?
    second = admit(invocation)
    assert_equal [1, 2], [first.ordinal, second.ordinal]
    assert_predicate execute(second, sse_success("recovered")), :applied?
    assert_equal "completed", invocation.reload.status
    assert_equal %w[failed completed], invocation.attempts.order(:ordinal).pluck(:status)

    receipts = UsageRecord.where(model_invocation_public_id: invocation.public_id).order(:attempt_ordinal)
    assert_equal [1, 2], receipts.pluck(:attempt_ordinal)
    assert_equal %w[failed succeeded], receipts.pluck(:status)
    expected_cost = BigDecimal("0.0000055")
    assert_equal [nil, expected_cost], receipts.pluck(:cost_amount)
    assert_equal 2, ModelUsageSummary.find_by!(subject_kind: "inference_request", subject_id: inference_request.id).request_count
    immutable_receipts = receipt_snapshots(receipts)

    # A second accepted request carries the same sealed input payload, so reclaiming
    # the first must leave the other request's actual content readable.
    retained = create_inference_request
    expected_payloads = inference_request.content_bodies.sole.entry_payloads
    assert_equal expected_payloads,
      retained.content_bodies.sole.entry_payloads
    assert_predicate InferenceRequests::Tombstone.call(inference_request: inference_request), :accepted?
    assert_equal 0, InferenceRequests::Reap.call(batch: 10)[:reaped]
    travel(InferenceRequest::RETENTION_PERIOD + 1.day) do
      assert_equal 1, InferenceRequests::Reap.call(batch: 10)[:reaped]
    end

    assert_not InferenceRequest.exists?(inference_request.id)
    assert_not ModelInvocation.exists?(invocation.id)
    assert_empty ModelInvocationAttempt.where(model_invocation_id: invocation.id)
    assert_not ModelUsageSummary.exists?(subject_kind: "inference_request", subject_id: inference_request.id)
    assert_equal ["same sealed request"], retained.content_bodies.sole.reload.parts.map(&:text)
    assert_equal expected_payloads, retained.content_bodies.sole.entry_payloads
    assert_equal immutable_receipts, receipt_snapshots(receipts)
    assert_equal [inference_request.public_id], receipts.reorder(nil).distinct.pluck(:inference_request_public_id)
    assert_equal [@workspace.public_id], receipts.reorder(nil).distinct.pluck(:workspace_public_id)
    assert_equal [@human.public_id], receipts.reorder(nil).distinct.pluck(:consumer_user_public_id)
    assert_equal [@human.public_id], receipts.reorder(nil).distinct.pluck(:payer_user_public_id)
    assert_equal [@billing_key], receipts.reorder(nil).distinct.pluck(:billing_subject_key)

    @human.update!(cost_limit: expected_cost)
    assert_predicate @human, :cost_limit_reached?,
      "reclaimed InferenceRequest receipts remain part of cumulative payer spend"

    assert_equal 2, ModelUsageRollups::BackfillHourly.call[:processed]
    assert_rollups(expected_cost)
    assert_equal 2, receipts.where.not(hourly_rolled_up_at: nil).count
    assert_equal immutable_receipts, receipt_snapshots(receipts)

    assert_equal 0, ModelUsageRollups::BackfillHourly.call[:processed]
    assert_rollups(expected_cost)
    assert_equal immutable_receipts, receipt_snapshots(receipts)
  end

  private

    def create_inference_request
      command = InferenceRequests::Create::Command.new(
        workspace: @workspace, creating_user: @human, workload: "text_generation",
        submitted: DevModelLane.submission_for("text_generation", model: DevModelLane::PRICED_TEXT_MODEL),
        configuration: {},
        input: [{ "role" => "user", "parts" => [{ "type" => "text", "text" => "same sealed request" }] }],
        upload_public_ids: [], billing_subject: @billing_key, idempotency_key: SecureRandom.uuid
      )
      result = InferenceRequests::Create.call(command: command, port: DevModelLane.port)
      assert_predicate result, :created?, result.refusal.inspect
      InferenceRequest.find_by!(public_id: result.accepted.fetch("inference_request_public_id"))
    end

    def admit(invocation)
      admission = ModelInvocations::AdmitQueuedWork.call.admitted.find { |entry| entry.invocation.id == invocation.id }
      assert_not_nil admission
      clear_enqueued_jobs
      admission.attempt
    end

    def execute(attempt, response)
      fake_dispatch(response) do |adapter|
        result = ModelInvocations::ExecuteAttempt.call(attempt: attempt, host: "solid_queue")
        assert_equal 1, adapter.requests.length, "each admitted ordinal sends exactly once"
        result
      end
    end

    def receipt_snapshots(receipts)
      receipts.reload.map do |receipt|
        receipt.attributes.except("hourly_rolled_up_at", "updated_at")
      end
    end

    def assert_rollups(expected_cost)
      %w[hour month].each do |kind|
        buckets = ModelUsageTimeBucket.where(billing_subject_key: @billing_key, bucket_kind: kind).order(:status)
        assert_equal %w[failed succeeded], buckets.pluck(:status)
        assert_equal [1, 1], buckets.pluck(:request_count)
        assert_equal [0, 2], buckets.pluck(:input_tokens)
        assert_equal [0, 3], buckets.pluck(:output_tokens)
        assert_equal [0, 5], buckets.pluck(:total_tokens)
        assert_equal [BigDecimal(0), expected_cost], buckets.pluck(:cost_amount)
        assert_equal [1, 1], buckets.pluck(:cost_known_request_count)
        assert_equal [@workspace.public_id], buckets.reorder(nil).distinct.pluck(:workspace_public_id)
        assert_equal [@human.public_id], buckets.reorder(nil).distinct.pluck(:payer_user_public_id)
      end
    end
end
