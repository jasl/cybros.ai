require "test_helper"

class Users::CollectErasedTest < ActiveSupport::TestCase
  setup do
    @account = accounts(:cybros)
    @owner = users(:owner)
  end

  test "physically removes an erased Agent together with its owned rows" do
    agent = create_agent_member(steward: @owner)
    address = agent.executors.create!(
      account: agent.account, executor_kind: :agent, display_name: "Agent app", status: :active,
      credential_epoch: 1, services: { agent: { tools: [], documents: [], environment: {} } }
    )
    entry = agent.store_entries.create!(namespace: "n", key: "k")
    collection = agent.memory_collections.create!(name: "notes")
    version = MemoryDocumentVersion.create!(account: @account, content: "note")
    document = collection.memory_documents.create!(name: "note.md", memory_document_version: version)
    assert_equal :removed, agent.remove
    Users::EraseRemoved.call(account: @account)

    result = Users::CollectErased.call

    assert_equal [1, 0], [result.collected, result.pending]
    assert_nil User.find_by(id: agent.id)
    assert_nil Executor.find_by(id: address.id)
    assert_not StoreEntry.exists?(entry.id)
    assert_not MemoryCollection.exists?(collection.id)
    assert_not MemoryDocument.exists?(document.id)
  end

  test "collects the historical work the erased Agent created" do
    agent = create_agent_member(steward: @owner)
    home = Workspace.create!(
      account: @account, creator: agent, owner: @owner,
      name: "Agent Home", access_mode: "private", agent_identifier: agent.agent_identifier
    )
    home_conversation = Conversation.create!(workspace: home, creating_user: agent, answering_user: agent)
    shared = workspaces(:shared)
    conversation = Conversation.create!(workspace: shared, creating_user: agent, answering_user: agent)
    conversation.turns.create!(
      position: 0, kind: "direct_reply", role: "assistant", status: "canceled",
      control_owner_user: @owner, answering_user: agent,
      speaker: Speakers::Resolve.member(account: @account, user: @owner)
    )
    Input.create!(
      account: @account, host: conversation, queue_position: 0, kind: "message",
      speaker: Speakers::Resolve.member(account: @account, user: @owner), authoring_user: agent
    )
    speaker = Speakers::Resolve.member(account: @account, user: agent)
    run = seed(model("a"), workspace: shared, creating_user: agent)
    run.with_lock { Runs::Stop.stop_now(run) }
    executor = agent.executors.create!(
      account: @account, executor_kind: :agent, display_name: "Agent app", status: :active,
      credential_epoch: 1, services: { agent: { tools: [], documents: [], environment: {} } }
    )
    user_upload = ContentUpload.create!(account: @account, creating_user: agent)
    executor_upload = ContentUpload.create!(account: @account, creating_executor: executor)
    assert_equal :removed, agent.remove
    Users::EraseRemoved.call(account: @account)

    result = Users::CollectErased.call

    assert_equal [1, 0], [result.collected, result.pending]
    assert_nil User.find_by(id: agent.id)
    assert_nil Workspace.find_by(id: home.id)
    assert_nil Conversation.find_by(id: home_conversation.id)
    assert_nil Conversation.find_by(id: conversation.id)
    assert_nil Run.find_by(id: run.id)
    assert_nil Speaker.find_by(id: speaker.id)
    assert_not ContentUpload.exists?(user_upload.id)
    assert_not ContentUpload.exists?(executor_upload.id)
  end

  test "stays pending while a surviving conversation's turn still names the Agent" do
    agent = create_agent_member(steward: @owner)
    conversation = Conversation.create!(
      workspace: workspaces(:shared), creating_user: @owner, answering_user: @owner
    )
    conversation.turns.create!(
      position: 0, kind: "direct_reply", role: "assistant", status: "canceled",
      control_owner_user: @owner, answering_user: agent,
      speaker: Speakers::Resolve.member(account: @account, user: @owner)
    )
    assert_equal :removed, agent.remove
    Users::EraseRemoved.call(account: @account)

    result = Users::CollectErased.call

    assert_equal [0, 1], [result.collected, result.pending]
    assert_predicate agent.reload, :erased?
    assert_predicate conversation.reload, :present?

    MemoryCollections::Drain.call(owner: conversation, budget: 100)
    conversation.destroy!

    result = Users::CollectErased.call
    assert_equal [1, 0], [result.collected, result.pending]
    assert_nil User.find_by(id: agent.id)
  end

  test "leaves removed but unerased members untouched" do
    agent = create_agent_member(steward: @owner)
    assert_equal :removed, agent.remove

    result = Users::CollectErased.call

    assert_equal [0, 0], [result.collected, result.pending]
    assert_predicate agent.reload, :removed?
    assert_not_predicate agent, :erased?
  end
end
