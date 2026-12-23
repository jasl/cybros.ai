require "test_helper"

class Users::EraseRemovedTest < ActiveSupport::TestCase
  setup do
    @account = accounts(:cybros)
    @owner = users(:owner)
  end

  test "erases only removed Agents, revokes the address, and preserves historical attribution" do
    agent = users(:agent)
    active = create_agent_member(steward: @owner, display_name: "Active")
    address = executors(:address)
    conversation = Conversation.create!(
      workspace: workspaces(:shared), creating_user: @owner, answering_user: agent
    )
    assert_equal :removed, agent.remove

    result = Users::EraseRemoved.call(account: @account)

    assert_equal [1, 0], [result.erased, result.pending]
    assert_predicate agent.reload, :erased?
    assert_predicate agent, :removed?
    assert_predicate address.reload, :revoked?
    assert_predicate active.reload, :active?
    assert_not_predicate active, :erased?
    assert_equal agent, conversation.reload.answering_user
    assert_equal :erased, agent.restore
    assert_not_includes @account.users.members, agent
    assert_not_includes @owner.stewarded_agents, agent
    assert_equal [0, 0], Users::EraseRemoved.call(account: @account).then { |repeat| [repeat.erased, repeat.pending] }
  end

  test "an erased registration identifier belongs to a fresh Agent on reconnection" do
    agent = create_agent_member(steward: @owner, agent_identifier: "reusable-installation")
    original_public_id = agent.public_id
    agent.remove
    Users::EraseRemoved.call(account: @account)

    replacement = create_agent_member(steward: @owner, agent_identifier: agent.agent_identifier)

    assert_not_equal original_public_id, replacement.public_id
    assert_equal agent.agent_identifier, replacement.agent_identifier
    assert_predicate agent.reload, :erased?
  end

  test "leaves a removed Agent restorable while its related work is still live" do
    agent = create_agent_member(steward: @owner)
    conversation = Conversation.create!(
      workspace: workspaces(:shared), creating_user: @owner, answering_user: agent
    )
    turn = conversation.turns.create!(
      position: 0, kind: "direct_reply", role: "assistant", status: "pending",
      control_owner_user: @owner, answering_user: agent,
      speaker: Speakers::Resolve.member(account: @account, user: @owner)
    )
    conversation.update!(active_turn: turn, timeline_position_head: 1)
    agent.remove

    result = Users::EraseRemoved.call(account: @account)

    assert_equal [0, 1], [result.erased, result.pending]
    assert_not_predicate agent.reload, :erased?
    assert_equal :restored, agent.restore

    assert_equal :removed, agent.remove
    turn.update!(status: "canceled")
    conversation.update!(active_turn: nil)
    result = Users::EraseRemoved.call(account: @account)
    assert_equal [1, 0], [result.erased, result.pending]
    assert_predicate agent.reload, :erased?
  end
end
