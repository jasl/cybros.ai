# @auth [MemberBearer]
class AgentAPI::V1::Workspaces::OutboxMessagesController < AgentAPI::V1::Workspaces::BaseController
  include AgentAPI::V1::WorkspaceScoped

  # @oas_include
  # @summary List due outbox messages
  # @tags Member, outbox
  # @parameter workspace_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @response_ref (401) #/components/responses/APIError
  # @response_ref (404) #/components/responses/APIError
  # @response_ref (429) #/components/responses/APIError
  # @response_ref (500) #/components/responses/ServerError
  # @response_ref (200) #/components/responses/AgentApiV1WorkspacesOutboxMessagesIndex
  def index
    limit = params.fetch(:limit, Outbox::ClaimDue::DEFAULT_LIMIT).to_i.clamp(1, 200)
    rows = ::Outbox::ClaimDue.call(
      workspace: @workspace,
      acting_user: acting_user,
      channel_key: params[:channel_key],
      limit: limit
    )
    render json: { outbox_messages: rows.map { |msg| serialize(msg) } }
  end

  # @oas_include
  # @summary Enqueue outbox message
  # @tags Member, outbox
  # @parameter workspace_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @request_body_ref #/components/requestBodies/AgentApiV1WorkspacesOutboxMessagesCreate
  # @response_ref (400) #/components/responses/APIError
  # @response_ref (401) #/components/responses/APIError
  # @response_ref (403) #/components/responses/APIError
  # @response_ref (404) #/components/responses/APIError
  # @response_ref (409) #/components/responses/APIError
  # @response_ref (422) #/components/responses/APIError
  # @response_ref (429) #/components/responses/APIError
  # @response_ref (500) #/components/responses/ServerError
  # @response_ref (200) #/components/responses/AgentApiV1WorkspacesOutboxMessagesShow
  # @response_ref (201) #/components/responses/AgentApiV1WorkspacesOutboxMessagesShow
  def create
    key = required_idempotency_key
    return if performed?

    fields = params.expect(outbox_message: [
      :channel_key, :thread_key, :body, :purpose, :conversation_public_id, metadata: {},
    ])
    conv = if fields[:conversation_public_id].present?
      Conversation.visible_to(acting_user, workspace: @workspace)
        .find_by!(public_id: fields[:conversation_public_id].to_s)
    end

    result = ::Outbox::Enqueue.call(
      workspace: @workspace,
      creating_user: acting_user,
      conversation: conv,
      channel_key: fields[:channel_key],
      thread_key: fields[:thread_key],
      purpose: fields.fetch(:purpose, "message"),
      body: fields[:body],
      metadata: fields[:metadata]&.to_h || {},
      idempotency_key: key
    )
    unless result.accepted?
      status = case result.refusal
      when :not_authorized then :forbidden
      when :idempotency_conflict then :conflict
      else :unprocessable_entity
      end
      return render_error(result.refusal, "Outbox enqueue refused", status: status)
    end

    response.set_header("Idempotency-Replayed", "true") if result.outcome == :replayed
    status_code = result.outcome == :enqueued ? :created : :ok
    render json: { outbox_message: serialize(result.message) }, status: status_code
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
