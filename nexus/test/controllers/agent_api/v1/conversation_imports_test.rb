require "test_helper"
require_relative "../../../test_helpers/conversation_api_test_helper"

class AgentAPI::V1::ConversationImportsTest < ActionDispatch::IntegrationTest
  include ConversationAPITestHelper

  test "imports terminal text with fresh identities and replays the receipt without executing history" do
    history = [{ role: "assistant", prompt: "Inspect", content: "Recorded answer", created_at: "2026-01-01T12:30:00Z" },
      { role: "user", content: "A note", visibility: "excluded_from_context" }]
    payload = { conversation: { title: "Imported", answering_user_public_id: users(:agent).public_id }, history: history }
    post "#{conversations_path}/import", as: :json, headers: auth("restore"), params: payload
    assert_response :created
    id = response.parsed_body.dig("conversation", "public_id")
    conversation = Conversation.find_by!(public_id: id)
    assert_equal 2, conversation.timeline_position_head
    assert_equal 0, conversation.inputs.count
    assert_equal 0, Run.count
    assert_equal ["import", "import"], conversation.turns.order(:position).map { |turn| turn.active_variant.source }
    get turns_path(conversation), headers: auth
    assert_response :success
    turns = response.parsed_body.fetch("turns")
    assert_equal ["Recorded answer", "A note"], turns.map { |turn| turn.dig("active_variant", "content") }
    assert_equal "Inspect", turns.first.dig("active_variant", "prompt_text")
    assert_equal "excluded_from_context", turns.last.fetch("visibility")
    assert_equal Time.iso8601(history.first[:created_at]), Time.iso8601(turns.first.fetch("created_at"))

    post "#{conversations_path}/import", as: :json, headers: auth("restore"), params: payload
    assert_response :created
    assert_equal id, response.parsed_body.dig("conversation", "public_id")
    assert_equal "true", response.headers["Idempotency-Replayed"]
    post "#{conversations_path}/import", as: :json, headers: auth("restore"), params: payload.merge(history: [])
    assert_response :conflict
    assert_equal 1, Conversation.count
  end

  test "accepts an empty history and empty conversation options" do
    post "#{conversations_path}/import", as: :json, headers: auth("empty"), params: { conversation: {}, history: [] }

    assert_response :created
    conversation = Conversation.find_by!(public_id: response.parsed_body.dig("conversation", "public_id"))
    assert_empty conversation.turns
  end

  test "rolls back invalid history and requires a writable workspace" do
    assert_no_difference ["Conversation.count", "Turn.count", "IdempotencyReceipt.count"] do
      post "#{conversations_path}/import", as: :json, headers: auth("bad"), params: {
        history: [{ role: "user", content: "first" }, { role: "assistant", content: "second", status: "running" }],
      }
      assert_response :unprocessable_entity
    end
    post "#{conversations_path}/import", as: :json, headers: auth("missing"), params: { history: "broken" }
    assert_response :bad_request
    post "#{conversations_path}/import", as: :json, headers: auth("malformed"), params: { conversation: "invalid", history: [] }
    assert_response :bad_request
    valid_row = { role: "user", content: "First entry" }
    ["invalid row", valid_row.merge(visibility: { bad: "value" }), valid_row.merge(extra: "value")].each do |row|
      post "#{conversations_path}/import", as: :json, headers: auth("invalid-row"), params: { history: [valid_row, row] }
      assert_response :bad_request
      assert_equal "parameter_invalid", response.parsed_body.dig("error", "code")
    end
    post "#{conversations_path}/import", as: :json, headers: auth("large"), params: {
      history: Array.new(1_001) { { role: "user", content: "entry" } },
    }
    assert_response :unprocessable_entity
    assert_equal 0, Conversation.count
    @workspace.update!(state: "archived", archived_at: Time.current)
    post "#{conversations_path}/import", as: :json, headers: auth("archived"), params: { history: [] }
    assert_response :forbidden
  end
end
