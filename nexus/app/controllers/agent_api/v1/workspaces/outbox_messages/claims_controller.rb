# @auth [MemberBearer]
class AgentAPI::V1::Workspaces::OutboxMessages::ClaimsController < AgentAPI::V1::Workspaces::BaseController
  include AgentAPI::V1::WorkspaceScoped

  DEFAULT_LEASE_SECONDS = 30
  MAX_LEASE_SECONDS = 300

  # @oas_include
  # @summary Claim due outbox messages with a visibility lease
  # @tags Member, outbox
  # @parameter workspace_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @request_body_ref #/components/requestBodies/AgentApiV1WorkspacesOutboxMessagesClaimsCreate
  # @response_ref (400) #/components/responses/APIError
  # @response_ref (401) #/components/responses/APIError
  # @response_ref (403) #/components/responses/APIError
  # @response_ref (404) #/components/responses/APIError
  # @response_ref (429) #/components/responses/APIError
  # @response_ref (500) #/components/responses/ServerError
  # @response_ref (200) #/components/responses/AgentApiV1WorkspacesOutboxMessagesIndex
  def create
    unless @workspace.writable_by?(acting_user)
      return render_error(:not_authorized, "Not authorized", status: :forbidden)
    end

    fields = params.permit(claim: [:channel_key, :limit, :lease_seconds]).fetch(:claim, {})
    limit = fields.fetch(:limit, Outbox::ClaimDue::DEFAULT_LIMIT).to_i.clamp(1, 200)
    lease = fields.fetch(:lease_seconds, DEFAULT_LEASE_SECONDS).to_i.clamp(1, MAX_LEASE_SECONDS)

    rows = ::Outbox::ClaimDue.call(
      workspace: @workspace,
      acting_user: acting_user,
      channel_key: fields[:channel_key],
      limit: limit,
      lease_seconds: lease
    )
    render json: { outbox_messages: rows.map { |msg| serialize(msg) } }
  end

  private

    def serialize(msg)
      {
        public_id: msg.public_id,
        conversation_public_id: msg.conversation&.public_id,
        channel_key: msg.channel_key,
        thread_key: msg.thread_key,
        purpose: msg.purpose,
        status: msg.status,
        body: msg.body,
        metadata: msg.metadata,
        attempts_count: msg.attempts_count,
        last_error: msg.last_error,
        dropped_reason: msg.dropped_reason,
        next_attempt_at: msg.next_attempt_at,
        sent_at: msg.sent_at,
        dropped_at: msg.dropped_at,
        created_at: msg.created_at,
      }
    end
end
