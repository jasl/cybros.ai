module Outbox
  class Enqueue
    Result = Data.define(:outcome, :message, :refusal) do
      def accepted? = refusal.nil?
    end

    def self.call(...) = new(...).call

    def initialize(workspace:, creating_user:, channel_key:, thread_key:, body:, idempotency_key:,
                   conversation: nil, purpose: "message", metadata: {})
      @workspace = workspace
      @creating_user = creating_user
      @channel_key = channel_key.to_s.strip
      @thread_key = thread_key.to_s.strip
      @body = body.to_s
      @idempotency_key = idempotency_key.to_s.strip
      @conversation = conversation
      @purpose = purpose.to_s
      @metadata = metadata.to_h
    end

    def call
      return refused(:not_authorized) unless @workspace.writable_by?(@creating_user)
      if @conversation && (@conversation.workspace_id != @workspace.id || !@conversation.writable_by?(@creating_user))
        return refused(:not_authorized)
      end

      existing = OutboxMessage.find_by(workspace_id: @workspace.id, idempotency_key: @idempotency_key)
      return settled_replay(existing) if existing

      message = OutboxMessage.create(
        account: @workspace.account,
        workspace: @workspace,
        conversation: @conversation,
        creating_user: @creating_user,
        channel_key: @channel_key,
        thread_key: @thread_key,
        purpose: @purpose,
        idempotency_key: @idempotency_key,
        body: @body,
        metadata: @metadata,
        next_attempt_at: DatabaseClock.now
      )
      return refused(:validation_failed) unless message.persisted?

      Result.new(outcome: :enqueued, message: message, refusal: nil)
    rescue ActiveRecord::RecordNotUnique
      winner = OutboxMessage.find_by!(workspace_id: @workspace.id, idempotency_key: @idempotency_key)
      settled_replay(winner)
    end

    private

      def settled_replay(existing)
        if same_envelope?(existing)
          Result.new(outcome: :replayed, message: existing, refusal: nil)
        else
          refused(:idempotency_conflict)
        end
      end

      def same_envelope?(existing)
        existing.conversation_id == @conversation&.id &&
          existing.channel_key == @channel_key &&
          existing.thread_key == @thread_key &&
          existing.purpose == @purpose &&
          existing.body == @body &&
          existing.metadata == @metadata.deep_stringify_keys
      end

      def refused(code) = Result.new(outcome: :refused, message: nil, refusal: code)
  end
end
