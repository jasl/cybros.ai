class EventItem < ApplicationRecord
  include AgeReapable

  RETENTION = 30.days
  INFERENCE_REQUEST_ITEM_TYPES = %w[
    run_status
    text_delta
    reasoning_delta
    provider_output_item_started
    provider_output_item_delta
    provider_output_item_completed
    usage
    result
    rollback
  ].freeze
  ITEM_TYPES = (%w[
    input_accepted
    input_edited
    input_deleted
    input_materialized
    input_blocked
    turn_created
    turn_status
    turn_variant
    task_status
    round_result
    usage
    attention_required
    context_trimmed
    context_compacted
    reasoning_replay_downgraded
    fork_created
    visibility
    soft_delete
    turn_deleted
    default_runner_changed
    task_readdressed
    task_deadline_extended
    access_changed
    handle_changed
    conversation_link_changed
    conversation_taken_over
    conversation_ended
  ] | INFERENCE_REQUEST_ITEM_TYPES).freeze

  attr_readonly :account_id, :event_id, :host_type, :host_id,
    :public_id, :sequence, :item_type, :occurred_at

  attribute :public_id, default: -> { SecureRandom.uuid_v7 }

  belongs_to :account
  belongs_to :event
  belongs_to :host, polymorphic: true

  scope :after_sequence, ->(sequence) { where(sequence: (sequence + 1)..) }

  validates :item_type, inclusion: { in: ITEM_TYPES }
  validates :sequence, numericality: { only_integer: true, greater_than: 0 }
  validates :occurred_at, presence: true
  validates :payload, bounded_json: { bound: :envelope_bound }

  def self.reap(batch: 1_000, retention: RETENTION)
    ids = where.not(host_type: "InferenceRequest")
      .older_than(retention).order(:created_at, :id).limit(batch).pluck(:id)
    where(id: ids).delete_all
  end
end
