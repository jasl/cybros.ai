require "test_helper"

# These recurring shells remain level-triggered and bounded: a partial pass
# sleeps until the next recurring wake, while a full window schedules exactly
# one immediate continuation.
class ModelWorkReapersTest < ActiveJob::TestCase
  include ActiveSupport::Testing::ConstantStubbing

  setup do
    @account = accounts(:cybros)
  end

  test "idle reaper jobs enqueue no continuation" do
    assert_no_enqueued_jobs(only: InferenceRequests::ReapJob) do
      InferenceRequests::ReapJob.perform_now
    end
  end

  test "hygiene receipt reap removes expired create receipts without collecting accepted work" do
    inference_request, receipt = expired_receipt

    assert_no_enqueued_jobs do
      Sweeps::Maintenance.reap_receipts
    end

    assert_not IdempotencyReceipt.exists?(receipt.id)
    assert InferenceRequest.exists?(inference_request.id), "receipt cleanup must not collect accepted work"
  end

  test "a partial InferenceRequest window reaps its tombstones without continuing" do
    inference_request = aged_tombstone

    stub_const(InferenceRequests::ReapJob, :BATCH, 2) do
      assert_no_enqueued_jobs(only: InferenceRequests::ReapJob) do
        InferenceRequests::ReapJob.perform_now
      end
    end

    assert_not InferenceRequest.exists?(inference_request.id)
  end

  test "a full InferenceRequest window enqueues exactly one continuation" do
    inference_request = aged_tombstone

    stub_const(InferenceRequests::ReapJob, :BATCH, 1) do
      assert_enqueued_jobs 1, only: InferenceRequests::ReapJob do
        assert_enqueued_with(job: InferenceRequests::ReapJob, args: []) do
          InferenceRequests::ReapJob.perform_now
        end
      end
    end

    assert_not InferenceRequest.exists?(inference_request.id)
  end

  test "a full scanned InferenceRequest window continues once after a lost delete" do
    result = Sweeps::Pass.new(counts: { scanned: 2, reaped: 1 }, more: true)

    reap = lambda do |batch:|
      assert_equal 2, batch
      result
    end

    InferenceRequests::Reap.stub(:call, reap) do
      stub_const(InferenceRequests::ReapJob, :BATCH, 2) do
        assert_enqueued_jobs 1, only: InferenceRequests::ReapJob do
          assert_enqueued_with(job: InferenceRequests::ReapJob, args: []) do
            InferenceRequests::ReapJob.perform_now
          end
        end
      end
    end
  end

  private

    def expired_receipt
      inference_request = create_inference_request
      receipt = IdempotencyReceipt.create!(
        account: inference_request.account,
        workspace: inference_request.workspace,
        acting_user: inference_request.creating_user,
        host: inference_request,
        operation: "inference_request_create",
        idempotency_key: SecureRandom.uuid,
        request_digest: SecureRandom.hex(32)
      )
      IdempotencyReceipt.where(id: receipt.id).update_all(created_at: 25.hours.ago)
      [inference_request, receipt]
    end

    def aged_tombstone
      inference_request = create_inference_request
      InferenceRequests::Tombstone.call(inference_request: inference_request)
      InferenceRequest.where(id: inference_request.id).update_all(tombstoned_at: 31.days.ago)
      inference_request
    end

    def create_inference_request
      InferenceRequest.create!(
        account: @account,
        workspace: workspaces(:shared),
        creating_user: users(:member),
        workload: "text_generation"
      ).tap do |inference_request|
        invocation = DevModelLane.create_invocation!(inference_request: inference_request)
        ModelInvocation.where(id: invocation.id).update_all(status: "completed")
      end
    end
end
