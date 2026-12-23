module Outbox
  class ApplySettlement
    Result = Data.define(:outcome, :message, :refusal) do
      def accepted? = refusal.nil?
    end

    def self.call(...) = new(...).call

    def initialize(message:, acting_user:, action:, error: nil, reason: nil, now: DatabaseClock.now)
      @message = message
      @acting_user = acting_user
      @action = action.to_s
      @error = error.to_s.presence
      @reason = reason.to_s.presence
      @now = now
    end

    def call
      unless @message.workspace.writable_by?(@acting_user) &&
             (@message.conversation.nil? || @message.conversation.writable_by?(@acting_user))
        return refused(:not_authorized)
      end

      @message.with_lock do
        return Result.new(outcome: :already_settled, message: @message, refusal: nil) unless @message.pending?

        case @action
        when "sent"
          @message.update!(status: "sent", sent_at: @now, last_error: nil)
          Result.new(outcome: :sent, message: @message, refusal: nil)
        when "failed"
          attempts = @message.attempts_count + 1
          delay = OutboxMessage.backoff_seconds_for(attempts)
          @message.update!(
            attempts_count: attempts,
            last_error: (@error || "delivery_failed").first(255),
            next_attempt_at: @now + delay.seconds
          )
          Result.new(outcome: :requeued, message: @message, refusal: nil)
        when "dropped"
          drop_reason = @reason || "channel_gone"
          unless OutboxMessage::DROPPED_REASONS.include?(drop_reason)
            return refused(:parameter_invalid)
          end

          @message.update!(
            status: "dropped",
            dropped_at: @now,
            dropped_reason: drop_reason,
            last_error: @error&.first(255)
          )
          Result.new(outcome: :dropped, message: @message, refusal: nil)
        else
          refused(:parameter_invalid)
        end
      end
    end

    private

      def refused(code) = Result.new(outcome: :refused, message: nil, refusal: code)
  end
end
