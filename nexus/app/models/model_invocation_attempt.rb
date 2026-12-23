class ModelInvocationAttempt < ApplicationRecord
  ADMISSION_SHAPES = %w[priced admitted_free unmetered].freeze
  STATUSES = %w[prepared running completed failed canceled timed_out].freeze
  ACTIVE_STATUSES = %w[prepared running].freeze

  attr_readonly :account_id, :model_invocation_id, :public_id, :ordinal, :admission_shape

  attribute :public_id, default: -> { SecureRandom.uuid_v7 }

  belongs_to :account
  belongs_to :model_invocation

  enum :status, STATUSES.index_by(&:itself), default: :prepared, validate: true, scopes: false

  validates :ordinal, numericality: { only_integer: true, greater_than: 0 }
  validates :admission_shape, inclusion: { in: ADMISSION_SHAPES }
  validates :deadline_at, presence: true

  scope :active, -> { where(status: ACTIVE_STATUSES) }

  def started? = provider_started_at.present?
end
