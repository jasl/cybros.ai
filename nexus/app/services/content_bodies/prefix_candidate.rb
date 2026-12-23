module ContentBodies
  # Resolves the most recent sealed request or loop-seed ContentBody on a
  # Conversation's visible assembly timeline (including inherited Fork turns),
  # allowing subsequent turns and Forked branches to store only their tail delta.
  module PrefixCandidate
    module_function

    def for_conversation(conversation, before_position:)
      return nil if conversation.nil? || (before_position && before_position <= 2)

      recent = conversation.timeline.entries(
        surface: :assembly,
        before_position: before_position,
        newest: true,
        limit: 4
      )
      recent.reverse_each do |entry|
        turn = entry.turn
        next unless turn.kind == "direct_reply" && turn.active_variant_id

        variant = turn.active_variant
        next if variant.nil? || variant.details_pruned_at.present?

        body = body_for_variant(variant, turn)
        return body if body&.sealed?
      end
      nil
    end

    def body_for_variant(variant, turn = nil)
      if variant.model_invocation_id
        ContentBody.find_by(model_invocation_id: variant.model_invocation_id, role: "request")
      elsif variant.source == "fork" && turn&.forked_from_variant_public_id.present?
        origin = Variant.find_by(
          account_id: variant.account_id,
          public_id: turn.forked_from_variant_public_id,
          details_pruned_at: nil
        )
        origin && body_for_variant(origin)
      else
        run = Run.find_by(variant_id: variant.id, details_pruned_at: nil)
        return nil if run.nil?

        seed = run.tasks.order(:id).first
        seed&.input_body
      end
    end
  end
end
