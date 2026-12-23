require "test_helper"

class SharedRateLimitTest < ActiveSupport::TestCase
  test "independent cache clients count requests in the same expiring window" do
    key = "rate-limit:test:#{SecureRandom.uuid}"
    first, second = Array.new(2) { ActiveSupport::Cache.lookup_store(:solid_cache_store) }
    assert_equal 1, first.increment(key, 1, expires_in: 1.minute)
    assert_equal 2, second.increment(key, 1, expires_in: 1.minute)
    travel 2.minutes do
      assert_equal 1, second.increment(key, 1, expires_in: 1.minute)
    end
  end
end
