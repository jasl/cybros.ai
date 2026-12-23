require "test_helper"

class SpeakersTest < Minitest::Test
  def test_owner_and_external_conversations_share_the_same_speaker_binding_and_default_to_index_mode
    own = Rho::Speakers.memory_context
    external = Rho::Speakers.memory_context(audience: "external")
    full = Rho::Speakers.memory_context(mode: "full")
    assert_equal "index", own.fetch("mode")
    assert_equal "index", external.fetch("mode")
    refute full.key?("mode")
    assert_equal %w[conversation speaker agent workspace], own.fetch("bindings").map { |row| row.fetch("name") }
    assert_equal %w[conversation speaker workspace], external.fetch("bindings").map { |row| row.fetch("name") }
    assert_equal own.fetch("bindings")[1], external.fetch("bindings")[1]
    assert_equal "read", external.fetch("bindings").last.fetch("access")
    assert_raises(ArgumentError) { Rho::Speakers.memory_context(audience: "unknown") }
    assert_raises(ArgumentError) { Rho::Speakers.memory_context(mode: "unknown") }
  end
end
