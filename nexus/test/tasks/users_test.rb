require "test_helper"
# Rake reaches a test process only through railties' prepare task, which Rails
# skips whenever the argv names a path or -n — so without this every focused
# invocation (including the file:LINE line minitest prints on failure) died on
# `uninitialized constant Rake::Task` before running anything.
require "rake"

class UsersTaskTest < ActiveSupport::TestCase
  setup do
    @previous_rake = Rake.application
    Rake.application = Rake::Application.new
    Rake::Task.define_task(:environment)
    load Rails.root.join("lib/tasks/users.rake")
  end

  teardown do
    Rake.application = @previous_rake
  end

  test "collect_erased removes drained tombstones and reports the ones still pinned" do
    pending_agent = create_agent_member(steward: users(:owner))
    conversation = Conversation.create!(
      workspace: workspaces(:shared), creating_user: users(:owner), answering_user: users(:owner)
    )
    conversation.turns.create!(
      position: 0, kind: "direct_reply", role: "assistant", status: "canceled",
      control_owner_user: users(:owner), answering_user: pending_agent,
      speaker: Speakers::Resolve.member(account: accounts(:cybros), user: users(:owner))
    )
    pending_agent.remove
    collectible = create_agent_member(steward: users(:owner))
    collectible.remove
    Users::EraseRemoved.call(account: accounts(:cybros))

    output = capture_io { Rake::Task["users:collect_erased"].invoke }.first

    assert_match(/Collected: 1/, output)
    assert_match(/Pending \(still referenced by historical work\): 1/, output)
    assert_match(/#{pending_agent.public_id}/, output)
    assert_no_match(/#{collectible.public_id}/, output)
    assert_nil User.find_by(id: collectible.id)
    assert_predicate pending_agent.reload, :erased?
  end
end
