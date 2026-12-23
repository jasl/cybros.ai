# Binds a Conversation (Ticket) to an external Source thread so matching
# ExternalTriggers fan out directly without re-running router evaluation.
class ThreadSubscription < ApplicationRecord
  include PublicIdentified

  MODES = %w[active context_only].freeze

  attr_readonly :account_id, :workspace_id, :conversation_id, :public_id, :source_key, :thread_key

  belongs_to :account, default: -> { conversation&.account }
  belongs_to :workspace, default: -> { conversation&.workspace }
  belongs_to :conversation

  enum :mode, MODES.index_by(&:itself), default: :active, validate: true, scopes: false

  validates :source_key, presence: true, length: { maximum: 64 }
  validates :thread_key, presence: true, length: { maximum: 192 }

  scope :live, -> { where(stopped_at: nil) }

  def stopped? = stopped_at.present?
end
