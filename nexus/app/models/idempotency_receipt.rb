# Single idempotency receipt table across Workspace, Conversation, Run, and InferenceRequest doors.
class IdempotencyReceipt < ApplicationRecord
  include AgeReapable

  IDEMPOTENCY_KEY_MAX_BYTES = 255
  RUN_APPEND_KEY_MAX_BYTES = 36
  RETENTION = 24.hours
  OPERATIONS = %w[
    workspace_create
    conversation_create
    input_create
    fork
    regeneration
    store_entry_create
    schedule_create
    link_create
    run_create
    run_append
    inference_request_create
  ].freeze
  UNBOUNDED_RESPONSE_OPERATIONS = %w[input_create regeneration schedule_create run_append].freeze

  attr_readonly :account_id, :workspace_id, :acting_user_id, :host_type, :host_id,
    :scope_key, :operation, :idempotency_key, :request_digest, :response_status, :response_body

  belongs_to :account, default: -> { workspace&.account || host&.account }
  belongs_to :workspace, optional: true
  belongs_to :acting_user, class_name: "User", optional: true
  belongs_to :host, polymorphic: true, optional: true

  scope :unexpired, -> { where("created_at >= NOW() - make_interval(secs => ?)", RETENTION.to_i) }

  before_validation :populate_scope_key, on: :create

  validates :operation, inclusion: { in: OPERATIONS }
  validates :scope_key, presence: true
  validates :idempotency_key, presence: true, uniqueness: { scope: :scope_key }
  validate :idempotency_key_within_byte_bound
  validates :request_digest, presence: true, format: { with: /\A[0-9a-f]{64}\z/ }
  validates :response_status, presence: true
  validates :response_body, bounded_json: { bound: :workspace_command_response_bound, shape: Hash },
    unless: -> { UNBOUNDED_RESPONSE_OPERATIONS.include?(operation) }

  class << self
    def digest_for(operation: nil, envelope:, workload: nil)
      if workload
        Nexus::CanonicalJson.digest({ "workload" => workload.to_s, "envelope" => envelope })
      elsif operation
        Nexus::CanonicalJson.digest({ "operation" => operation.to_s, "envelope" => envelope })
      else
        Digest::SHA256.hexdigest(Nexus::CanonicalJson.encode(envelope))
      end
    end

    def scope_key_for(operation:, account_id:, workspace_id: nil, acting_user_id: nil, host_type: nil, host_id: nil)
      op = operation.to_s
      case op
      when "workspace_create"
        "account:#{account_id}:user:#{acting_user_id}:workspace_create"
      when "conversation_create"
        "workspace:#{workspace_id}:user:#{acting_user_id}:conversation_create"
      when "run_create"
        "workspace:#{workspace_id}:user:#{acting_user_id}:run_create"
      when "inference_request_create"
        "workspace:#{workspace_id}:user:#{acting_user_id}:inference_request_create"
      when "run_append"
        "run:#{host_id}:append"
      when "schedule_create"
        "host:#{host_type}:#{host_id}:user:#{acting_user_id}:schedule_create"
      when "store_entry_create"
        if host_id
          "host:#{host_type}:#{host_id}:user:#{acting_user_id}:store_entry_create"
        else
          "workspace:#{workspace_id}:user:#{acting_user_id}:store_entry_create"
        end
      when "input_create", "fork", "regeneration", "link_create"
        "host:#{host_type}:#{host_id}:user:#{acting_user_id}:op:#{op}"
      else
        "custom:#{account_id}:#{op}"
      end
    end
  end

  private

    def populate_scope_key
      return if scope_key.present?

      self.scope_key = self.class.scope_key_for(
        operation: operation,
        account_id: account_id,
        workspace_id: workspace_id,
        acting_user_id: acting_user_id,
        host_type: host_type,
        host_id: host_id
      )
    end

    def idempotency_key_within_byte_bound
      max = operation == "run_append" ? RUN_APPEND_KEY_MAX_BYTES : IDEMPOTENCY_KEY_MAX_BYTES
      if idempotency_key && idempotency_key.bytesize > max
        errors.add(:idempotency_key, :too_long, count: max)
      end
    end
end
