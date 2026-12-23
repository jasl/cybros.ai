require "test_helper"

class CableDeliveryOrderTest < ActiveSupport::TestCase
  CHANNEL = "cable_delivery_order:#{SecureRandom.hex(4)}".freeze
  CHUNKS = ["weighing it up car", "efully"].freeze
  DELIVERY_WAIT = 10

  test "the streamer is one thread, so a batch reaches the socket in FIFO order" do
    assert_equal 1, ActionCable.server.config.executor_pool_size,
      "the transcript stream has no sequence; its order is the streamer's FIFO"
  end

  test "two messages broadcast back-to-back are delivered in order however long the first takes" do
    adapter = ActionCable::SubscriptionAdapter::PgNotify.new(ActionCable.server)
    delivered = Queue.new
    ready = Queue.new
    adapter.subscribe(CHANNEL, lambda { |payload|
      sleep 0.2 if payload == CHUNKS.first
      delivered << payload
    }, -> { ready << true })
    ready.pop(timeout: DELIVERY_WAIT)

    CHUNKS.each { |chunk| adapter.broadcast(CHANNEL, chunk) }

    seen = Array.new(CHUNKS.size) { delivered.pop(timeout: DELIVERY_WAIT) }
    assert_equal CHUNKS, seen,
      "the deltas were joined out of order on the way to the socket: #{seen.compact.join.inspect}"
  ensure
    adapter&.shutdown
  end

  test "payloads exceeding PostgreSQL's single-frame NOTIFY limit chunk and reassemble transparently" do
    adapter = ActionCable::SubscriptionAdapter::PgNotify.new(ActionCable.server)
    delivered = Queue.new
    ready = Queue.new
    adapter.subscribe(CHANNEL, ->(payload) { delivered << payload }, -> { ready << true })
    ready.pop(timeout: DELIVERY_WAIT)

    large_payload = JSON.generate("type" => "turn", "text" => "x" * 28_000)
    adapter.broadcast(CHANNEL, large_payload)

    assert_equal large_payload, delivered.pop(timeout: DELIVERY_WAIT)
  ensure
    adapter&.shutdown
  end
end
