# The public aggregate for direct model work. Status is derived from its latest ModelInvocation.
class InferenceRequest < ApplicationRecord
  include EventHost
  include ModelSelectionCapture

  RETENTION_PERIOD = 30.days

  attr_readonly :account_id, :workspace_id, :creating_user_id, :public_id,
    :workload, :model_selection, :fallback_models

  attribute :public_id, default: -> { SecureRandom.uuid_v7 }

  belongs_to :account, default: -> { workspace&.account }
  belongs_to :workspace
  belongs_to :creating_user, class_name: "User"

  has_many :model_invocations, dependent: :destroy, inverse_of: :inference_request
  has_one :model_invocation, -> { order(id: :desc) }, inverse_of: :inference_request
  has_many :content_bodies, dependent: :destroy, inverse_of: :inference_request

  validates :workload, presence: true
  validates :workload, inclusion: { in: Nexus::ModelWorkloads::ALL }, allow_nil: true
  validate :creator_must_share_the_account

  scope :listable, -> { where(tombstoned_at: nil) }
  scope :tombstoned_before, ->(cutoff) { where(tombstoned_at: ..cutoff) }

  def visible_to?(user)
    !tombstoned? && workspace.browsable? && workspace.data_accessible_by?(user)
  end

  def readable_by?(user) = visible_to?(user)

  def status
    invocation = model_invocation
    return nil if invocation.nil?
    return "running" if invocation.undecided?

    invocation.work_status
  end

  def terminal? = ModelInvocation::TERMINAL_STATUSES.include?(status)

  def tombstoned? = tombstoned_at.present?

  private

    def creator_must_share_the_account
      return if creating_user.nil? || account_id.nil?

      errors.add(:creating_user, :cross_account) unless
        creating_user.account_id == account_id
    end
end
