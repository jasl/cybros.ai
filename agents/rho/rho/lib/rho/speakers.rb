module Rho
  # The application owner is a conversation participant, independent of the
  # Agent credential that submits their words. Every ingress uses this identity.
  module Speakers
    MODES = %w[full index].freeze

    def self.owner(client:, agent_public_id:)
      client.profile.register_ingress_speaker(channel_key: "rho:#{agent_public_id}",
        external_id: "owner", display_name: "Owner")
    end

    def self.memory_context(audience: "owner", mode: "index", speaker_public_id: nil)
      raise ArgumentError, "unknown Bot audience" unless BotSettings::AUDIENCES.include?(audience)
      raise ArgumentError, "unknown memory mode" unless MODES.include?(mode)

      speaker_source = { "scope" => "speaker" }
      speaker_source["speaker_public_id"] = speaker_public_id.to_s unless speaker_public_id.to_s.empty?
      bindings = [
        { "name" => "conversation", "source" => { "scope" => "conversation" }, "access" => "read_write" },
        { "name" => "speaker", "source" => speaker_source, "access" => "read_write" },
      ]
      bindings << { "name" => "agent", "source" => { "scope" => "agent" }, "access" => "read_write" } if audience == "owner"
      bindings << { "name" => "workspace", "source" => { "scope" => "workspace" }, "access" => audience == "external" ? "read" : "read_write" }
      context = { "bindings" => bindings }
      context["mode"] = "index" if mode == "index"
      context
    end
  end
end
