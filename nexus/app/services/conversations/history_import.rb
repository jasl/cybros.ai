module Conversations
  # The caller owns a newly created conversation in the create receipt's transaction.
  # Only terminal text is materialized. A file cannot supply principals or work to dispatch.
  class HistoryImport
    class Invalid < StandardError
      attr_reader :code

      def initialize(code)
        @code = code
        super(code.to_s)
      end
    end

    MAX_TURNS = 1_000

    def self.call(conversation, history)
      author = conversation.creating_user
      speaker = Speakers::Resolve.member(account: conversation.account, user: author)
      position = conversation.timeline_position_head
      visible = 0
      history.each do |row|
        role = row["role"]
        visibility = row.fetch("visibility", "visible")
        status = row.fetch("status", "completed")
        prompt = row["prompt"]
        content = String.try_convert(row["content"])
        unless content && Turn::ROLES.include?(role) && Turn::VISIBILITIES.include?(visibility) &&
            Turn::TERMINAL_STATUSES.include?(status) && (!row.key?("prompt") || (role == "assistant" && String.try_convert(prompt)))
          raise Invalid, :validation_failed
        end
        created = row.key?("created_at") ? timestamp(row["created_at"]) : Time.current
        turn = conversation.turns.create!(position: position, kind: prompt ? "direct_reply" : "message",
          role: role, status: status, visibility: visibility, speaker: speaker, control_owner_user: author, created_at: created)
        variant = turn.variants.create!(position: 0, source: "import", status: status, created_at: created)
        { "prompt" => prompt, "content" => content }.compact.each do |body_role, text|
          body = ContentBodies::Replace.call(owner: variant, role: body_role, entries: [{ "text" => text }], seal: true)
          raise Invalid, body.refusal unless body.accepted?
        end
        variant.update_content_preview(content)
        turn.update!(active_variant: variant)
        position += 1
        visible += 1 if visibility == "visible"
      end
      conversation.update!(timeline_position_head: position, context_revision: conversation.context_revision + visible,
        last_activity_at: Time.current)
    end

    def self.timestamp(value)
      Time.iso8601(String.try_convert(value) || "")
    rescue ArgumentError
      raise Invalid, :validation_failed
    end
  end
end
