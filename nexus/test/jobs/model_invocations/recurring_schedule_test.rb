require "test_helper"

class ModelInvocations::RecurringScheduleTest < ActiveSupport::TestCase
  test "consolidated recovery and hygiene jobs are registered identically in production and development" do
    production = recurring_schedule

    assert_equal "Sweeps::RecoveryJob", production.dig("kernel_recovery_sweep", "class")
    assert_equal "every minute", production.dig("kernel_recovery_sweep", "schedule")
    assert_equal "Sweeps::HygieneJob", production.dig("kernel_hygiene_reap", "class")
    assert_equal production, recurring_schedule("development")
  end
end
