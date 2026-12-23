# One immutable external event from a Source (GitHub, Feishu, Telegram, webhook),
# deduplicated per (workspace, source_key, external_id) and tracking its fan-out
# and handback disposition across subscribed Ticket conversations.
class ExternalTrigger < ApplicationRecord
  include PublicIdentified

  ACTOR_KINDS = %w[human bot system].freeze

  attr_readonly :account_id, :workspace_id, :public_id, :source_key, :external_id,
    :thread_key, :actor_id, :actor_kind, :addressed, :payload, :entries

  belongs_to :account, default: -> { workspace&.account }
  belongs_to :workspace

  validates :source_key, presence: true, length: { maximum: 64 }
  validates :external_id, presence: true, length: { maximum: 160 }
  validates :thread_key, presence: true, length: { maximum: 192 }
  validates :actor_id, length: { maximum: 128 }, allow_nil: true
  validates :actor_kind, inclusion: { in: ACTOR_KINDS }
  validates :payload, bounded_json: { bound: :envelope_bound, shape: Hash }
  validates :disposition, bounded_json: { bound: :envelope_bound, shape: Hash }

  def human_actor? = actor_kind == "human"

  def visible_disposition(user)
    owned, context, router, handbacks = disposition.values_at("owned_by", "context_to", "routed_to", "handed_back")
    owned = Array(owned)
    context = Array(context)
    handbacks = Hash(handbacks)
    ids = owned | context | handbacks.keys | Array(router)
    visible = Conversation.visible_to(user, workspace: workspace).where(public_id: ids).pluck(:public_id)
    {
      "owned_by" => owned & visible,
      "context_to" => context & visible,
      "handed_back" => handbacks.slice(*visible),
      "routed_to" => (router if visible.include?(router)),
    }.compact
  end

  def active_owner_public_ids
    owned = Array(disposition["owned_by"])
    handed_back = Hash(disposition["handed_back"]).keys
    owned - handed_back
  end
end
