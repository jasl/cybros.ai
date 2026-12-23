require "test_helper"
require "rho/skill_drafts"
require_relative "support/environment_fixtures"

class SkillDraftsTest < Minitest::Test
  class ApprovalContext < Rho::Daemon::Context
    def initialize(client) = @client = client
    def clock = -> { Time.now }
    def member_plane(request, **) = yield(@client, "ws-2", nil, request)
  end

  def setup
    @store = RhoTest::EnvironmentFixtures::FakeStore.new
    @now = Time.utc(2026, 11, 26, 9, 0, 0)
    @drafts = Rho::SkillDrafts.new(store: -> { @store }, clock: -> { @now })
  end

  def test_propose_updates_existing_scope_and_name_and_removes_cleanly
    first = @drafts.propose(
      name: "weekly-digest", scope: "agent",
      description: "Summarize the week's commitments and open items.",
      content: "# Weekly Digest\n1. Check commitments.\n",
      conversation_public_id: "conv-1", workspace_public_id: "ws-1",
    )
    assert_equal "weekly-digest", first.name
    assert_equal "agent", first.scope
    assert_equal "conv-1", first.conversation_public_id
    assert_equal [first], @drafts.list

    @now += 60
    updated = @drafts.propose(
      name: "weekly-digest", scope: "agent",
      description: "Revised summary.", content: "# Weekly Digest v2\n",
    )
    assert_equal first.public_id, updated.public_id
    assert_equal "Revised summary.", @drafts.fetch(first.public_id).description
    assert_equal 1, @drafts.list.length

    removed = @drafts.remove(first.public_id)
    assert_equal first.public_id, removed.public_id
    assert_empty @drafts.list
  end

  def test_workspace_approval_cannot_redirect_a_draft
    draft = @drafts.propose(name: "weekly", scope: "workspace", workspace_public_id: "ws-1",
      description: "Summary", content: "Prepare a summary.")
    other = @drafts.propose(name: "weekly", scope: "workspace", workspace_public_id: "ws-2",
      description: "Another summary", content: "Prepare a different summary.")
    refute_equal draft.public_id, other.public_id
    profile = Data.define(:store_entries).new(@store)
    client = Data.define(:profile).new(profile)
    ctx = ApprovalContext.new(client)
    refusal = Rho::Extensions::Ops::SkillRoutes.approve_draft(
      { "public_id" => draft.public_id, "revision" => draft.revision, "workspace_public_id" => "ws-2" }, ctx)
    assert_equal 400, refusal.status
    assert_equal "ws-1", @drafts.fetch(draft.public_id).workspace_public_id
  end

  def test_stale_approval_cannot_publish_or_remove_the_replacement
    fields = { name: "weekly", scope: "agent", description: "Summary" }
    preview = @drafts.propose(**fields, content: "First version")
    current = @drafts.propose(**fields, content: "Second version")
    profile = Data.define(:store_entries).new(@store)
    ctx = ApprovalContext.new(Data.define(:profile).new(profile))
    refusal = Rho::Extensions::Ops::SkillRoutes.approve_draft(
      { "public_id" => preview.public_id, "revision" => preview.to_h.fetch(:revision) }, ctx)
    assert_equal 409, refusal.status
    assert_nil @drafts.remove(preview.public_id, revision: preview.revision)
    assert_equal current, @drafts.fetch(preview.public_id)
    assert_equal current, @drafts.remove(current.public_id, revision: current.revision)
  end

  def test_invalid_skill_names_scopes_or_bounds_are_refused
    [
      { name: "Invalid_Name", scope: "agent", description: "desc", content: "body" },
      { name: "-leading", scope: "agent", description: "desc", content: "body" },
      { name: "valid", scope: "workspace", description: "desc", content: "body" },
      { name: "valid", scope: "conversation", description: "desc", content: "body" },
      { name: "valid", scope: "agent", description: "", content: "body" },
      { name: "valid", scope: "agent", description: "x" * 1025, content: "body" },
      { name: "valid", scope: "agent", description: "desc", content: "   " },
    ].each do |fields|
      assert_raises(Rho::SkillDrafts::Error) { @drafts.propose(**fields) }
    end
    assert_empty @drafts.list
  end
end
