module Triggers
  # Idempotent external event intake and ThreadSubscription fan-out:
  # - Deduplicates on (workspace, source_key, external_id).
  # - Active subscriptions receive human triggers as runnable `direct_reply`
  #   inputs (resuming idle/completed Ticket conversations without router Eval)
  #   and bot/system triggers as passive context `message` inputs.
  # - Context-only subscriptions receive passive `message` inputs without
  #   claiming follow-up ownership.
  # - Unowned human/addressed triggers route to `router_conversation` when provided.
  class Ingest
    Result = Data.define(:outcome, :trigger, :fanned_out_public_ids, :routed_to_public_id, :refusal) do
      def accepted? = refusal.nil?
      def duplicate? = outcome == :duplicate
    end

    def self.call(...) = new(...).call

    def initialize(workspace:, acting_user:, source_key:, external_id:, thread_key:,
                   text:, actor_id: nil, actor_kind: "human", addressed: false,
                   delivery_mode: nil, payload: {}, router_conversation: nil, model: nil)
      @workspace = workspace
      @acting_user = acting_user
      @source_key = source_key.to_s.strip
      @external_id = external_id.to_s.strip
      @thread_key = thread_key.to_s.strip
      @text = text.to_s
      @actor_id = actor_id.to_s.strip.presence
      @actor_kind = actor_kind.to_s
      @addressed = addressed == true
      @delivery_mode = delivery_mode.to_s.presence
      @payload = payload.to_h
      @router_conversation = router_conversation
      @model = model
    end

    def call
      return refused(:not_authorized) unless @workspace.writable_by?(@acting_user)
      if @router_conversation && !@router_conversation.writable_by?(@acting_user)
        return refused(:not_authorized)
      end
      if @source_key.empty? || @external_id.empty? || @thread_key.empty? || @text.strip.empty?
        return refused(:parameter_invalid)
      end
      return refused(:parameter_invalid) unless ExternalTrigger::ACTOR_KINDS.include?(@actor_kind)
      if @delivery_mode && !Input::DELIVERY_MODES.include?(@delivery_mode)
        return refused(:parameter_invalid)
      end

      existing = ExternalTrigger.find_by(
        workspace_id: @workspace.id, source_key: @source_key, external_id: @external_id
      )
      return duplicate_result(existing) if existing

      result = nil
      ExternalTrigger.transaction(requires_new: true) do
        result = ingest_fresh
        raise ActiveRecord::Rollback unless result.accepted?
      end
      result
    rescue ActiveRecord::RecordNotUnique
      winner = ExternalTrigger.find_by(
        workspace_id: @workspace.id, source_key: @source_key, external_id: @external_id
      )
      raise unless winner

      duplicate_result(winner)
    end

    private

      def ingest_fresh
        entries = [{ "text" => @text }]
        trigger = ExternalTrigger.create!(
          account: @workspace.account,
          workspace: @workspace,
          source_key: @source_key,
          external_id: @external_id,
          thread_key: @thread_key,
          actor_id: @actor_id,
          actor_kind: @actor_kind,
          addressed: @addressed,
          payload: @payload,
          entries: entries,
          disposition: { "owned_by" => [], "context_to" => [], "handed_back" => {} }
        )

        subscriptions = ThreadSubscription.live
          .where(workspace_id: @workspace.id, source_key: @source_key, thread_key: @thread_key)
          .order(:id)
          .to_a

        recipients = subscriptions.map(&:conversation_id)
        recipients << @router_conversation.id if @router_conversation
        conversations = Conversation.where(id: recipients).order(:id).lock.index_by(&:id)
        owned_by = []
        context_to = []
        subscriptions.each do |sub|
          conv = conversations[sub.conversation_id]
          if conv.nil? || conv.tombstoned? || conv.archived? || conv.stopped_run_blocking? || !conv.writable_by?(@acting_user)
            next
          end

          if sub.active? && trigger.human_actor?
            accepted = deliver_input(conv, kind: "direct_reply")
            return refused(accepted.outcome) unless accepted.accepted?

            owned_by << conv.public_id
          else
            accepted = deliver_input(conv, kind: "message")
            return refused(accepted.outcome) unless accepted.accepted?

            context_to << conv.public_id
          end
        end

        routed_id = nil
        if owned_by.empty? && @router_conversation && (trigger.human_actor? || @addressed)
          accepted = deliver_input(@router_conversation, kind: "direct_reply")
          return refused(accepted.outcome) unless accepted.accepted?

          routed_id = @router_conversation.public_id
        end

        trigger.update!(
          disposition: {
            "owned_by" => owned_by,
            "context_to" => context_to,
            "routed_to" => routed_id,
            "handed_back" => {},
          }.compact
        )

        Result.new(
          outcome: :stored,
          trigger: trigger,
          fanned_out_public_ids: owned_by + context_to,
          routed_to_public_id: routed_id,
          refusal: nil
        )
      end

      def deliver_input(conversation, kind:)
        provider_id, model_ref = resolve_model_for(conversation, kind: kind)
        # Active human triggers default to `steer` (matching rho/Claude Code):
        # if the conversation is mid-run, the follow-up steers the next round
        # checkpoint; if idle, Inputs::Create automatically falls back to `queue`.
        effective_delivery = if kind == "direct_reply"
          @delivery_mode || "steer"
        else
          "queue"
        end
        Conversations::Inputs::Create.call(
          Conversations::Inputs::Create::Command.new(
            host: conversation,
            acting_user: @acting_user,
            kind: kind,
            role: "user",
            entries: [{ "text" => @text }],
            visible_in_context: true,
            delivery_mode: effective_delivery,
            context_mode: nil,
            context_options: nil,
            expected_context_revision: nil,
            expected_tail_turn_public_id: nil,
            provider_id: provider_id,
            model_ref: model_ref,
            reasoning_effort: nil,
            request_options: nil
          )
        )
      end

      def resolve_model_for(conversation, kind:)
        return [nil, nil] unless kind == "direct_reply"

        ref = @model.presence || conversation.answering_user.default_model.presence
        return [nil, nil] if ref.nil?

        parsed = Nexus::ModelRef.parse(ref)
        [parsed.provider_id, parsed.model_ref]
      end

      def duplicate_result(trigger)
        disp = trigger.disposition
        fanned = Array(disp["owned_by"]) + Array(disp["context_to"])
        Result.new(
          outcome: :duplicate,
          trigger: trigger,
          fanned_out_public_ids: fanned,
          routed_to_public_id: disp["routed_to"],
          refusal: nil
        )
      end

      def refused(reason)
        Result.new(outcome: :refused, trigger: nil, fanned_out_public_ids: [], routed_to_public_id: nil, refusal: reason)
      end
  end
end
