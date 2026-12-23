require "test_helper"

class DaemonWireTest < Minitest::Test
  def test_replacing_the_transport_preserves_ownership_until_shutdown
    injected = Object.new
    wire = Rho::Daemon::Wire.new(base_url: "https://nexus.example", api_transport: injected)
    assert_same injected, wire.transport
    assert_nil wire.close

    wire.api_transport = nil
    owned = wire.transport
    closed = 0
    owned.define_singleton_method(:close) { closed += 1; nil }

    wire.api_transport = injected
    assert_same injected, wire.transport
    wire.api_transport = nil
    assert_same owned, wire.transport
    wire.api_transport = injected
    wire.close
    assert_equal 1, closed
  end
end
