# Durable outgoing channel message with strict per-(conversation, channel, thread)
# FIFO head-of-line ordering, exponential retry backoff, and drop receipts.
class OutboxMessage < ApplicationRecord
  include PublicIdentified

  STATUSES = %w[pending sent dropped].freeze
  PURPOSES = %w[acknowledgement answer result attention message].freeze
  DROPPED_REASONS = %w[channel_gone channel_ignored withdrawn delivery_uncertain].freeze
  BLOCKING_FAILURE_THRESHOLD = 3
  INITIAL_BACKOFF_SECONDS = 5
  MAX_BACKOFF_SECONDS = 300
  MAX_BODY_BYTES = 65_536

  attr_readonly :account_id, :workspace_id, :conversation_id, :creating_user_id,
    :public_id, :channel_key, :thread_key, :purpose, :idempotency_key

  belongs_to :account, default: -> { workspace&.account }
  belongs_to :workspace
  belongs_to :conversation, optional: true
  belongs_to :creating_user, class_name: "User"

  enum :status, STATUSES.index_by(&:itself), default: :pending, validate: true, scopes: false

  validates :channel_key, presence: true, length: { maximum: 64 }
  validates :thread_key, presence: true, length: { maximum: 192 }
  validates :purpose, inclusion: { in: PURPOSES }
  validates :idempotency_key, presence: true, length: { maximum: 160 }
  validates :body, presence: true
  validate :body_within_byte_limit
  validates :dropped_reason, inclusion: { in: DROPPED_REASONS }, allow_nil: true
  validates :metadata, bounded_json: { bound: :workspace_metadata_bound, shape: Hash }
  validates :next_attempt_at, presence: true

  def self.backoff_seconds_for(attempts_count)
    [INITIAL_BACKOFF_SECONDS * (2**[attempts_count - 1, 0].max), MAX_BACKOFF_SECONDS].min
  end

  private

    def body_within_byte_limit
      if body && body.bytesize > MAX_BODY_BYTES
        errors.add(:body, :too_long, count: MAX_BODY_BYTES)
      end
    end
end
