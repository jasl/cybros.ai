require "test_helper"
require "test_helpers/conversation_api_test_helper"

class AgentAPI::V1::ConversationReplySeedLoadingTest < ActionDispatch::IntegrationTest
  include ConversationAPITestHelper
  include RunLaneTestHelper

  setup do
    @agent = users(:agent)
    declare_tools!(@agent)
  end

  test "scheduling a reply reads and seals its seed body without per-message queries" do
    one = schedule_seed(1)
    many = schedule_seed(21)

    assert_operator one.length, :>, 0
    assert_operator many.length, :<=, one.length, -> {
      "More messages must not add per-message body queries while scheduling the accepted reply.\n" \
        "One message:\n#{one.join("\n")}\nMany messages:\n#{many.join("\n")}"
    }
  end

  private

    def schedule_seed(size)
      conversation = Conversation.create!(workspace: @workspace,
        creating_user: @human, answering_user: @agent)
      entries = Array.new(size) do |index|
        { "role" => index.even? ? "user" : "assistant",
          "parts" => [{ "type" => "text", "text" => "Message #{size}:#{index}" }] }
      end
      clear_enqueued_jobs
      post inputs_path(conversation), headers: auth(SecureRandom.uuid), as: :json,
        params: { input: { kind: "direct_reply", context_mode: "raw",
                           model: { model: "dev/mock-text" }, entries: entries } }
      assert_response :accepted

      Current.reset
      perform_enqueued_jobs(only: Conversations::Inputs::DrainJob)
      turn = conversation.turns.sole
      variant = turn.active_variant
      run = variant.run
      assert_not_nil run

      # The request accepted asynchronous work. Measure its scheduler after the
      # input writer has finished, so writes cannot hide per-entry seed reads.
      queries = body_queries do
        Runs::ScheduleJob.perform_now(run.id)
      end
      assert_equal 1, queries.grep(/\AINSERT INTO "content_bodies"/).length,
        "scheduling seals the invocation request body in a single INSERT"
      get request_path(conversation, turn, variant), headers: auth
      assert_response :ok
      assert_equal entries, response.parsed_body.dig("request", "entries")
      queries
    end

    def body_queries
      queries = []
      subscriber = ->(_name, _start, _finish, _id, payload) {
        sql = payload.fetch(:sql)
        if !payload[:cached] && sql.match?(/\A(?:SELECT\b.*\bFROM|INSERT INTO) "content_bodies"/m)
          queries << sql
        end
      }
      ActiveSupport::Notifications.subscribed(subscriber, "sql.active_record") do
        ApplicationRecord.uncached { yield }
      end
      queries
    end
end
