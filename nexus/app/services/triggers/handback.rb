module Triggers
  # Releases a Ticket Conversation's ownership of an out-of-scope human follow-up
  # once, routing the candidate (with the handback reasons) to `router_conversation`
  # when no other subscribed Ticket still owns it.
  class Handback
    Result = Data.define(:queued, :trigger, :refusal) do
      def accepted? = refusal.nil?
    end

    def self.call(...) = new(...).call

    def initialize(trigger:, conversation:, acting_user:, reason:, router_conversation: nil, model: nil)
      @trigger = trigger
      @conversation = conversation
      @acting_user = acting_user
      @reason = reason.to_s.strip
      @router_conversation = router_conversation
      @model = model
    end

    def call
      unless @trigger.workspace.writable_by?(@acting_user) && @conversation.writable_by?(@acting_user)
        return Result.new(queued: false, trigger: nil, refusal: :not_authorized)
      end
      if @router_conversation && !@router_conversation.writable_by?(@acting_user)
        return Result.new(queued: false, trigger: nil, refusal: :not_authorized)
      end
      return Result.new(queued: false, trigger: nil, refusal: :parameter_invalid) if @reason.empty?

      ExternalTrigger.transaction do
        Conversation.where(id: [@conversation.id, @router_conversation&.id].compact).order(:id).lock.load
        subscription = ThreadSubscription.live.lock.find_by(
          conversation_id: @conversation.id, source_key: @trigger.source_key, thread_key: @trigger.thread_key
        )
        @trigger.lock!
        disp = @trigger.disposition.deep_dup
        owned_by = Array(disp["owned_by"])
        handed_back = Hash(disp["handed_back"])
        unless owned_by.include?(@conversation.public_id) && !handed_back.key?(@conversation.public_id)
          next Result.new(queued: false, trigger: @trigger, refusal: nil)
        end

        handed_back[@conversation.public_id] = @reason
        routed = (owned_by - handed_back.keys).empty? && @router_conversation.present? && disp["routed_to"].nil?
        if routed
          input = route_input
          next Result.new(queued: false, trigger: nil, refusal: input.outcome) unless input.accepted?

          disp["routed_to"] = @router_conversation.public_id
        end
        subscription&.update!(stopped_at: DatabaseClock.now)
        @trigger.update!(disposition: disp.merge("handed_back" => handed_back))
        Result.new(queued: routed, trigger: @trigger, refusal: nil)
      end
    end

    private

      def route_input
        ref = @model.presence || @router_conversation.answering_user.default_model
        parsed = ref ? Nexus::ModelRef.parse(ref) : nil
        text = "[Handed back from #{@conversation.public_id}: #{@reason}]\n#{@trigger.entries.first&.fetch("text", "")}"
        Conversations::Inputs::Create.call(
          Conversations::Inputs::Create::Command.new(
            host: @router_conversation,
            acting_user: @acting_user,
            kind: "direct_reply",
            role: "user",
            entries: [{ "text" => text }],
            visible_in_context: true,
            delivery_mode: "queue",
            context_mode: nil,
            context_options: nil,
            expected_context_revision: nil,
            expected_tail_turn_public_id: nil,
            provider_id: parsed&.provider_id,
            model_ref: parsed&.model_ref,
            reasoning_effort: nil,
            request_options: nil
          )
        )
      end
  end
end
