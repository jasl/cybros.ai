require "test_helper"

class ModelInvocations::WakeTest < ActiveJob::TestCase
  test "all workloads notify model_runner directly and skip Solid Queue jobs outside test fallback" do
    signals = []

    described.stub(:notify_runner_after_commit, ->(sig = described::ADMIT_SIGNAL) { signals << sig }) do
      assert_no_enqueued_jobs do
        assert_equal 1, described.after_commit_batch(
          attempts: [build_attempt(workload: "image_generation")],
          enqueue_fallback: false
        )
      end
    end

    assert_equal [described::ADMIT_SIGNAL], signals
  end

  test "test fallback enqueues RunJob carrying only the durable attempt identity" do
    attempt = build_attempt

    assert_enqueued_with(job: ModelInvocations::RunJob) do
      described.after_commit_batch(attempts: [attempt], enqueue_fallback: true)
    end

    enqueued = enqueued_jobs.sole
    assert_equal [attempt.public_id], enqueued["arguments"] || enqueued[:args]
    assert_nil enqueued["scheduled_at"] || enqueued[:at]
  end

  test "a batch coalesces its runner notification into one signal" do
    attempts = 3.times.map { build_attempt }
    signals = []

    described.stub(:notify_runner_after_commit, ->(sig = described::ADMIT_SIGNAL) { signals << sig }) do
      assert_equal 3, described.after_commit_batch(attempts: attempts, enqueue_fallback: false)
    end

    assert_equal [described::ADMIT_SIGNAL], signals
  end

  test "an enqueue inside a rolled-back transaction never reaches the queue" do
    attempt = build_attempt

    assert_no_enqueued_jobs do
      ApplicationRecord.transaction do
        described.after_commit_batch(attempts: [attempt], enqueue_fallback: true)
        raise ActiveRecord::Rollback
      end
    end
  end

  private

    def build_attempt(workload: "text_generation")
      ModelInvocationAttempt.new(
        public_id: SecureRandom.uuid_v7,
        model_invocation: ModelInvocation.new(workload: workload)
      )
    end

    def described = ModelInvocations::Wake
end
