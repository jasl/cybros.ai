require "test_helper"

# A nil phase cursor is durable only for one continuation chain. The job must
# serialize it explicitly beside the still-live cursor; otherwise the next hop
# would silently restart the parked walk and recover the quadratic scan.
class DependencyBlockedReaperJobsTest < ActiveJob::TestCase
  test "executor continuation carries both the parked and live cursor" do
    # The pair the executor sweep hand-carries: the shutdown walk's, then the reap walk's.
    result = Sweeps::Pass.new(counts: { converged: 0, reaped: 0, scanned: 1 }, cursor: [nil, 84], more: true)

    Executor.stub(:converge, result) do
      assert_enqueued_with(
        job: Executors::ConvergeJob,
        args: [nil, 84]
      ) do
        Executors::ConvergeJob.perform_now
      end
    end
  end
end
