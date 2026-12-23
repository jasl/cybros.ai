require "test_helper"

class AgeReapableTest < ActiveSupport::TestCase
  REAPERS = [
    IdempotencyReceipt,
    EventItem,
  ].freeze

  test "the age reapers share AgeReapable and each names its retention" do
    REAPERS.each do |model|
      assert_includes model.ancestors, AgeReapable, model.name
      assert_kind_of ActiveSupport::Duration, model::RETENTION, model.name
    end
    assert_equal AgeReapable::ClassMethods, IdempotencyReceipt.method(:reap).owner
  end

  test "reap deletes past the retention window, oldest first, and leaves young rows alone" do
    old, older, young = %w[old older young].map { |key| receipt(key) }
    IdempotencyReceipt.where(id: old.id).update_all(created_at: 25.hours.ago)
    IdempotencyReceipt.where(id: older.id).update_all(created_at: 26.hours.ago)

    assert_equal 1, IdempotencyReceipt.reap(batch: 1)
    assert_not IdempotencyReceipt.exists?(older.id)
    assert_equal 1, IdempotencyReceipt.reap
    assert_equal 0, IdempotencyReceipt.reap
    assert IdempotencyReceipt.exists?(young.id)
  end

  private

    def receipt(key)
      IdempotencyReceipt.create!(
        account: workspaces(:shared).account, workspace: workspaces(:shared), acting_user: users(:member),
        operation: "workspace_create", idempotency_key: key, request_digest: SecureRandom.hex(32),
        response_status: 201, response_body: { "ok" => true }
      )
    end
end
