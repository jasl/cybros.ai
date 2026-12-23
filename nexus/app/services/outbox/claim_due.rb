module Outbox
  # Returns ready-to-deliver OutboxMessages in strict per-(conversation, channel, thread)
  # FIFO order: a message waits behind any earlier pending message of the same
  # conversation and thread that has failed fewer than BLOCKING_FAILURE_THRESHOLD times,
  # while messages of other conversations proceed independently.
  class ClaimDue
    DEFAULT_LIMIT = 50

    def self.call(workspace:, acting_user: nil, channel_key: nil, limit: DEFAULT_LIMIT,
                  lease_seconds: 0, now: DatabaseClock.now)
      leasing = lease_seconds.positive?
      return [] if leasing && acting_user && !workspace.writable_by?(acting_user)

      scope = ready_scope(workspace: workspace, acting_user: acting_user, channel_key: channel_key, now: now, leasing: leasing)
      return scope.limit(limit).to_a unless leasing

      OutboxMessage.transaction do
        claimed = scope.lock("FOR UPDATE SKIP LOCKED").limit(limit).to_a
        if claimed.any?
          OutboxMessage.where(id: claimed.map(&:id))
            .update_all(next_attempt_at: now + lease_seconds.seconds, updated_at: now)
        end
        claimed
      end
    end

    class << self
      private

        def ready_scope(workspace:, acting_user:, channel_key:, now:, leasing:)
          scope = OutboxMessage.where(workspace_id: workspace.id, status: "pending")
            .where(next_attempt_at: ..now)
          if acting_user
            conversations = Conversation.visible_to(acting_user, workspace: workspace)
            conversations = conversations.full_access_by(acting_user) if leasing
            scope = scope.merge(
              OutboxMessage.where(conversation_id: nil).or(OutboxMessage.where(conversation_id: conversations.select(:id)))
            )
          end
          scope = scope.where(channel_key: channel_key.to_s) if channel_key.present?

          blocked_sql = <<~SQL.squish
            outbox_messages.conversation_id IS NOT NULL
            AND EXISTS (
              SELECT 1 FROM outbox_messages earlier
              WHERE earlier.conversation_id = outbox_messages.conversation_id
                AND earlier.channel_key = outbox_messages.channel_key
                AND earlier.thread_key = outbox_messages.thread_key
                AND earlier.status = 'pending'
                AND earlier.attempts_count < #{OutboxMessage::BLOCKING_FAILURE_THRESHOLD}
                AND earlier.id < outbox_messages.id
            )
          SQL
          scope.where.not(blocked_sql).order(:next_attempt_at, :id)
        end
    end
  end
end
