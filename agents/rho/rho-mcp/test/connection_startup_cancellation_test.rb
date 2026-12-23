require "test_helper"

class ConnectionStartupCancellationTest < Minitest::Test
  include McpTest::Helpers

  def test_canceling_the_startup_thread_reaps_the_child_acquired_before_publication
    spawned = Queue.new
    resume_startup = Queue.new
    row = McpTest.real_row(args: ["sleep"])
    connection = Rho::Mcp::Connection.new(row, transport_factory: McpTest.real_transport_factory)
    # Pause after spawning the real child, before the transport receives it.
    trace = TracePoint.new(:return) do |event|
      spawned << event.return_value
      resume_startup.pop
    end
    worker = Thread.new do
      trace.enable(target: Rho::Env::OwnedProcess.method(:spawn), target_thread: Thread.current) do
        connection.open!
      end
    end
    process = spawned.pop(timeout: 5)
    assert process, "the real child was acquired during startup"
    group = process.group_pid
    assert process_group_alive?(group)

    worker.kill
    resume_startup << :continue
    assert worker.join(5), "the interrupted startup releases its child within the normal close bound"
    refute process_group_alive?(group), "no unannounced child outlives its startup owner"
    refute_predicate connection, :connected?
  ensure
    worker&.kill
    resume_startup&.push(:continue)
    worker&.join(5)
    connection&.close
    process&.kill_and_reap
  end
end
