require "test_helper"

class PersonalReachOutboxTest < Minitest::Test
  CONN_ID = "019a1111-2222-7333-8444-555555555551".freeze
  OutboxMsg = Data.define(:channel_key, :thread_key, :body)

  def test_personal_agent_key_is_accepted_alongside_named_bot_uuids
    document = {
      "connections" => { CONN_ID => { "name" => "Primary", "enabled" => true, "token" => "tok-1" } },
      "bots" => {
        "personal" => {
          "enabled" => true,
          "connection_public_id" => CONN_ID,
          "target" => { "chat_id" => "42" },
          "owner_id" => "42",
        },
      },
    }
    bindings = Rho::IngressTelegram::Settings.bindings(document)
    assert_equal ["personal"], bindings.keys
    assert bindings.fetch("personal").enabled?

    ctx = Object.new
    selected_audience = nil
    selected = Rho::IngressTelegram.agent_selector(ctx, "personal") { |row| selected_audience = row.fetch(:audience) }
    assert_equal "personal", selected
    assert_equal "owner", selected_audience
  end

  def test_outbox_poll_follows_cursors_for_dedicated_and_shared_workspaces
    calls = []
    pages = Data.define(:items, :next_after)
    workspaces = Object.new
    workspaces.define_singleton_method(:list) do |dedicated_to_current_agent:, after:, limit:|
      calls << [dedicated_to_current_agent, after, limit]
      pages.new(["#{dedicated_to_current_agent}-#{after || 1}"], after ? nil : "page2")
    end
    yielded = []
    coordinator = Rho::IngressTelegram::Coordinator.allocate
    coordinator.send(:each_outbox_workspace, Data.define(:workspaces).new(workspaces)) { |ws| yielded << ws }
    assert_equal [[true, nil, 20], [true, "page2", 20], [false, nil, 20], [false, "page2", 20]], calls
    assert_equal %w[true-1 true-page2 false-1 false-page2], yielded
  end

  def test_outbox_adapter_distinguishes_sent_channel_gone_and_uncertain
    host = Rho::Extensions::Host.new(
      home: Rho::Home.resolve(base_url: "https://nexus.example", root: Dir.mktmpdir),
      log: nil, clock: -> { Time.now }, config: Rho::Config.from_hash({}), processes: nil, serving_tools: false,
    )
    coordinator = Rho::IngressTelegram::Coordinator.new(
      host: host,
      settings: {},
      connections: { CONN_ID => Rho::IngressTelegram::ConnectionSettings.new("name" => "Primary", "enabled" => true, "token" => "tok-1") },
    )

    calls = []
    fake_conn = Object.new
    fake_conn.define_singleton_method(:with_send) do |_entry, progress: false, &block|
      _ = progress
      fake_client = Object.new
      fake_client.define_singleton_method(:call) do |method, params|
        calls << [method, params]
        case params[:text]
        when "ok"
          { "message_id" => 10 }
        when "kicked"
          raise Rho::IngressTelegram::Client::Refused.new(code: 403, description: "Forbidden: bot was kicked from the group chat")
        when "drop"
          raise Rho::IngressTelegram::Client::Unavailable.new(reason: :eof, ambiguous: true)
        else
          nil
        end
      end
      block.call(fake_client)
    end
    fake_conn.define_singleton_method(:throttle) { |_s| nil }
    coordinator.instance_variable_get(:@transports).fetch(CONN_ID).connection = fake_conn

    assert_equal [:dropped, "channel_ignored"],
      coordinator.send(:deliver_outbox_message, OutboxMsg.new("telegram:#{CONN_ID}", "42", "😀" * 2049))
    assert_empty calls

    assert_equal :sent,
      coordinator.send(:deliver_outbox_message, OutboxMsg.new("telegram:#{CONN_ID}", "-10099:7", "ok"))
    assert_equal ["sendMessage", { chat_id: "-10099", text: "ok", message_thread_id: 7 }], calls.last

    assert_equal [:dropped, "channel_gone"],
      coordinator.send(:deliver_outbox_message, OutboxMsg.new("telegram:#{CONN_ID}", "42", "kicked"))

    assert_equal :uncertain,
      coordinator.send(:deliver_outbox_message, OutboxMsg.new("telegram:#{CONN_ID}", "42", "drop"))
  end
end
