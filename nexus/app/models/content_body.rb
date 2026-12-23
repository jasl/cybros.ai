# A named, ordered content projection owned by exactly one record.
# Ordinary bodies store their entries inline as JSONB (compressed by PG TOAST);
# multi-round Agentic requests, multi-turn history requests, and Fork branches
# optionally reference an immutable sealed `prefix_body_id` (bounded to
# MAX_PREFIX_DEPTH hops before checkpointing) and store only their tail delta
# in `entries`, achieving both single-table simplicity and O(N) storage.
class ContentBody < ApplicationRecord
  include Searchable
  ROLE_MAX_LENGTH = 32
  MAX_PREFIX_DEPTH = 12
  OWNER_ROLES = {
    inference_request: %w[input],
    model_invocation: %w[request response reasoning reasoning_trace tool_calls],
    input: %w[input],
    variant: %w[content prompt preface reasoning reasoning_trace steers reference],
    task: %w[input output steers tool_receipts],
    task_operation: %w[observation],
  }.freeze

  attr_readonly :account_id, :role, :inference_request_id, :model_invocation_id,
    :input_id, :variant_id, :task_id, :task_operation_id

  belongs_to :account, default: -> { owner&.account }
  belongs_to :prefix_body, class_name: "ContentBody", optional: true
  belongs_to :inference_request, optional: true, inverse_of: :content_bodies
  belongs_to :model_invocation, optional: true, inverse_of: :content_bodies
  belongs_to :input, optional: true, inverse_of: :content_bodies
  belongs_to :variant, optional: true, inverse_of: :content_bodies
  belongs_to :task, optional: true, inverse_of: :content_bodies
  belongs_to :task_operation, optional: true, inverse_of: :content_bodies

  has_many :content_body_uploads, inverse_of: :content_body
  has_many :content_uploads, through: :content_body_uploads

  before_destroy :detach_dependents

  validates :role, presence: true, length: { maximum: ROLE_MAX_LENGTH }
  validate :owner_and_role_must_match
  validate :seal_is_write_once
  validate :sealed_content_is_immutable

  class << self
    def preload_for_render(bodies)
      bodies = bodies.to_a
      ActiveRecord::Associations::Preloader.new(
        records: bodies, associations: { content_uploads: { file_attachment: :blob } }
      ).call
      preload_prefix_chains(bodies)
      bodies
    end

    def preload_prefix_chains(bodies)
      chained = bodies.select { |body| body.prefix_body_id.present? && !body.entry_payloads_cached? }
      return bodies if chained.empty?

      by_id = bodies.index_by(&:id)
      frontier = chained.map(&:prefix_body_id).uniq - by_id.keys
      while frontier.any?
        ancestors = where(id: frontier)
          .select(:id, :prefix_body_id, :prefix_offset, :prefix_length, :head_entries, :entries).to_a
        break if ancestors.empty?

        ancestors.each { |row| by_id[row.id] = row }
        frontier = ancestors.filter_map(&:prefix_body_id).uniq - by_id.keys
      end

      chained.each do |body|
        steps = []
        cursor = body
        while cursor
          steps << cursor
          cursor = cursor.prefix_body_id && by_id[cursor.prefix_body_id]
        end
        ordered = steps.reverse
        reconstructed = ordered.first.entries
        ordered.drop(1).each do |step|
          slice = reconstructed.slice(step.prefix_offset, step.prefix_length) || []
          reconstructed = step.head_entries + slice + step.entries
        end
        body.cache_entry_payloads(reconstructed)
      end
      bodies
    end

    def resolve_chain_payloads(body)
      sql = sanitize_sql_array([<<~SQL.squish, body.id])
        WITH RECURSIVE chain AS (
          SELECT id, prefix_body_id, prefix_offset, prefix_length, head_entries::text, entries::text, 0 AS hop
          FROM content_bodies
          WHERE id = ?
          UNION ALL
          SELECT parent.id, parent.prefix_body_id, parent.prefix_offset, parent.prefix_length,
                 parent.head_entries::text, parent.entries::text, chain.hop + 1
          FROM content_bodies parent
          INNER JOIN chain ON chain.prefix_body_id = parent.id
          WHERE chain.hop <= #{MAX_PREFIX_DEPTH + 4}
        )
        SELECT prefix_offset, prefix_length, head_entries, entries FROM chain ORDER BY hop DESC
      SQL
      rows = with_connection { |conn| conn.select_rows(sql) }
      return [] if rows.empty?

      reconstructed = JSON.parse(rows.first[3])
      rows.drop(1).each do |offset, length, head_raw, tail_raw|
        slice = reconstructed.slice(offset.to_i, length.to_i) || []
        reconstructed = JSON.parse(head_raw) + slice + JSON.parse(tail_raw)
      end
      reconstructed
    end

    # Safely deletes a relation of ContentBodies: promotes any surviving external
    # children into self-contained checkpoints first, clears internal chain links
    # among the deleted set, and deletes the rows in one statement.
    def delete_bodies(relation)
      target_ids = relation.pluck(:id)
      return 0 if target_ids.empty?

      detach_external_dependents(target_ids)
      where(id: target_ids).where.not(prefix_body_id: nil)
        .update_all(prefix_body_id: nil, prefix_offset: 0, prefix_length: 0, chain_depth: 0)
      where(id: target_ids).delete_all
    end

    def detach_external_dependents(target_ids)
      ids = Array(target_ids)
      return if ids.empty?

      dependents = where(prefix_body_id: ids).where.not(id: ids).to_a
      return if dependents.empty?

      preload_prefix_chains(dependents)
      now = Time.current
      dependents.each do |child|
        child.update_columns(
          entries: child.entry_payloads,
          head_entries: [],
          prefix_body_id: nil,
          prefix_offset: 0,
          prefix_length: 0,
          chain_depth: 0,
          updated_at: now
        )
      end
    end

    def output_bytes_by_node(node_ids)
      return {} if node_ids.empty?

      where(task_id: node_ids, role: "output")
        .group(:task_id).sum(:byte_size)
        .transform_values(&:to_i)
    end
  end

  def effective_text
    readable_text || canonical_entry_text
  end

  def entry_payloads
    return @resolved_entry_payloads if defined?(@resolved_entry_payloads)

    @resolved_entry_payloads = prefix_body_id.nil? ? entries : self.class.resolve_chain_payloads(self)
  end

  def entry_payloads_cached?
    defined?(@resolved_entry_payloads)
  end

  def cache_entry_payloads(payloads)
    @resolved_entry_payloads = payloads
  end

  def reload(*)
    remove_instance_variable(:@resolved_entry_payloads) if defined?(@resolved_entry_payloads)
    super
  end

  def native_reasoning?
    entry_payloads.any? do |payload|
      case payload["type"]
      when "reasoning_item" then true
      when "tool_call_item" then payload.dig("payload", "provider_payload", "thoughtSignature").present?
      else
        Array(payload["parts"]).any? { |part| part["type"] == "reasoning" || part["thought_signature"].present? }
      end
    end
  end

  def parts
    entry_payloads.flat_map do |payload|
      payload.key?("parts") ? Nexus::TextInputMessage.from_h(payload).parts : []
    end
  end

  def upload_parts
    return [] if content_uploads.empty?

    rows = content_uploads.index_by(&:public_id)
    parts.filter_map do |part|
      rows.fetch(part.upload_public_id) if part.type == Nexus::InputParts::UPLOAD
    end
  end

  def request_uploads(workload)
    workload == "image_generation" ? upload_parts : content_uploads.to_a
  end

  def sealed? = sealed_at.present?

  def owner_readable_by?(user)
    owner = OWNER_ROLES.keys.find { |name| public_send(:"#{name}_id").present? }
    return false if owner.nil?

    public_send(owner).readable_by?(user)
  end

  def seal(at: Time.current)
    return self if sealed?

    update!(sealed_at: at)
    self
  end

  private

    def detach_dependents
      self.class.detach_external_dependents([id])
    end

    def canonical_entry_text
      entry_payloads.map { |payload| Nexus::CanonicalJson.encode(payload) }.join("\n").presence
    end

    def sealed_content_is_immutable
      return unless sealed_at_was.present?

      %i[readable_text role byte_size entries head_entries prefix_body_id prefix_offset prefix_length chain_depth].each do |attribute|
        errors.add(attribute, :readonly) if public_send(:"#{attribute}_changed?")
      end
    end

    def seal_is_write_once
      return unless sealed_at_changed? && sealed_at_was.present?

      errors.add(:sealed_at, :readonly)
    end

    def owner
      inference_request || model_invocation || input || variant ||
        task || task_operation
    end

    def owner_and_role_must_match
      owners = OWNER_ROLES.keys.select do |owner|
        public_send(:"#{owner}_id").present?
      end
      unless owners.one?
        errors.add(:base, :not_exactly_one_owner)
        return
      end

      errors.add(:role, :inclusion) unless OWNER_ROLES.fetch(owners.first).include?(role)
    end
end
