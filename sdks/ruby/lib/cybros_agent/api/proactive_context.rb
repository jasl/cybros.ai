module CybrosAgent
  module Api
    ThreadSubscription = Data.define(:public_id, :conversation_public_id, :source_key, :thread_key,
      :mode, :stopped_at, :created_at)
    ExternalTrigger = Data.define(:public_id, :source_key, :external_id, :thread_key, :actor_id,
      :actor_kind, :addressed, :disposition, :created_at)
    TriggerIngestion = Data.define(:outcome, :trigger, :fanned_out_conversation_public_ids,
      :routed_conversation_public_id)
    TriggerHandback = Data.define(:queued, :disposition)
    OutboxMessage = Data.define(:public_id, :conversation_public_id, :channel_key, :thread_key,
      :purpose, :status, :body, :metadata, :attempts_count, :last_error, :dropped_reason,
      :next_attempt_at, :sent_at, :dropped_at, :created_at)

    module ProactiveProjections
      include WorkspaceProjections
      include Fields

      SHAPES = {
        ThreadSubscription => {
          public_id: :string, conversation_public_id: :string, source_key: :string,
          thread_key: :string, mode: :string, stopped_at: :nullable_string, created_at: :string,
        },
        ExternalTrigger => {
          public_id: :string, source_key: :string, external_id: :string,
          thread_key: :nullable_string, actor_id: :nullable_string, actor_kind: :string,
          addressed: :boolean, disposition: :json_object_or_empty, created_at: :string,
        },
        TriggerIngestion => {
          outcome: :string, trigger: [:shape, ExternalTrigger],
          fanned_out_conversation_public_ids: :string_list,
          routed_conversation_public_id: :nullable_string,
        },
        TriggerHandback => { queued: :boolean, disposition: :json_object_or_empty },
        OutboxMessage => {
          public_id: :string, conversation_public_id: :nullable_string, channel_key: :string,
          thread_key: :string, purpose: :string, status: :string, body: :string,
          metadata: :json_object_or_empty, attempts_count: :integer,
          last_error: :nullable_string, dropped_reason: :nullable_string,
          next_attempt_at: :nullable_string, sent_at: :nullable_string,
          dropped_at: :nullable_string, created_at: :string,
        },
      }.freeze
    end

    class ThreadSubscriptionsContext
      include ProactiveProjections

      def initialize(dispatch:, path:)
        @dispatch = dispatch
        @path = path
      end

      def list
        shapes(ThreadSubscription, @dispatch.call(@path), "thread_subscriptions")
      end

      def create(source_key:, thread_key:, mode: UNSET)
        body = fields(
          source_key: required_string(source_key, "source_key"),
          thread_key: required_string(thread_key, "thread_key"),
          mode: mode
        )
        answer = @dispatch.call(@path, method: :post, body: { "thread_subscription" => body }, success: [200, 201])
        shape(ThreadSubscription, answer, "thread_subscription")
      end

      def delete(public_id)
        @dispatch.call("#{@path}/#{path_segment(public_id, "public_id")}", method: :delete, success: [204])
        nil
      end
    end

    class TriggersContext
      include ProactiveProjections

      def initialize(dispatch:, path:)
        @dispatch = dispatch
        @path = path
      end

      def create(source_key:, external_id:, thread_key: UNSET, text: UNSET, actor_id: UNSET,
                 actor_kind: UNSET, addressed: UNSET, delivery_mode: UNSET,
                 router_conversation_public_id: UNSET, model: UNSET, payload: UNSET)
        body = fields(
          source_key: required_string(source_key, "source_key"),
          external_id: required_string(external_id, "external_id"),
          thread_key:, text:, actor_id:, actor_kind:, addressed:, delivery_mode:,
          router_conversation_public_id:, model:, payload:
        )
        answer = @dispatch.call(@path, method: :post, body: { "trigger" => body }, success: [200, 201])
        shape(TriggerIngestion, answer)
      end

      def handback(trigger_public_id, conversation_public_id:, reason:,
                   router_conversation_public_id: UNSET, model: UNSET)
        body = fields(
          conversation_public_id: required_string(conversation_public_id, "conversation_public_id"),
          reason: required_string(reason, "reason"),
          router_conversation_public_id:, model:
        )
        target = "#{@path}/#{path_segment(trigger_public_id, "trigger_public_id")}/handback"
        shape(TriggerHandback, @dispatch.call(target, method: :post, body: { "handback" => body }))
      end
    end

    class OutboxMessagesContext
      include ProactiveProjections

      Created = Data.define(:outbox_message, :replayed) do
        def replayed? = replayed
        def public_id = outbox_message.public_id
      end

      def initialize(dispatch:, path:)
        @dispatch = dispatch
        @path = path
      end

      def list(channel_key: nil, limit: nil)
        shapes(OutboxMessage, @dispatch.call(@path, params: query(channel_key:, limit:)), "outbox_messages")
      end

      def claim(channel_key: UNSET, limit: UNSET, lease_seconds: UNSET)
        payload = fields(channel_key:, limit:, lease_seconds:)
        shapes(
          OutboxMessage,
          @dispatch.call("#{@path}/claim", method: :post, body: { "claim" => payload }),
          "outbox_messages"
        )
      end

      def create(channel_key:, thread_key:, body:, idempotency_key:, purpose: UNSET,
                 conversation_public_id: UNSET, metadata: UNSET)
        payload = fields(
          channel_key: required_string(channel_key, "channel_key"),
          thread_key: required_string(thread_key, "thread_key"),
          body: required_string(body, "body"),
          purpose:, conversation_public_id:, metadata:
        )
        answer = @dispatch.call_accepting(@path, method: :post, body: { "outbox_message" => payload },
          headers: { "Idempotency-Key" => required_string(idempotency_key, "idempotency_key") }, success: [200, 201])
        Created.new(outbox_message: shape(OutboxMessage, answer.body, "outbox_message"), replayed: answer.replayed)
      end

      def settle(outbox_message_public_id, action:, error: UNSET, reason: UNSET)
        payload = fields(action: required_string(action, "action"), error:, reason:)
        target = "#{@path}/#{path_segment(outbox_message_public_id, "outbox_message_public_id")}/settlement"
        shape(OutboxMessage, @dispatch.call(target, method: :post, body: { "settlement" => payload }), "outbox_message")
      end
    end
  end
end
