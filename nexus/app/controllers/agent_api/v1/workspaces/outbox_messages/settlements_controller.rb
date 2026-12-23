# @auth [MemberBearer]
class AgentAPI::V1::Workspaces::OutboxMessages::SettlementsController < AgentAPI::V1::Workspaces::BaseController
  include AgentAPI::V1::WorkspaceScoped

  # @oas_include
  # @summary Settle outbox message delivery
  # @tags Member, outbox
  # @parameter workspace_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @parameter outbox_message_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @request_body_ref #/components/requestBodies/AgentApiV1WorkspacesOutboxMessagesSettlementsCreate
  # @response_ref (400) #/components/responses/APIError
  # @response_ref (401) #/components/responses/APIError
  # @response_ref (403) #/components/responses/APIError
  # @response_ref (404) #/components/responses/APIError
  # @response_ref (429) #/components/responses/APIError
  # @response_ref (500) #/components/responses/ServerError
  # @response_ref (200) #/components/responses/AgentApiV1WorkspacesOutboxMessagesShow
  def create
    message = OutboxMessage.where(workspace_id: @workspace.id)
      .find_by!(public_id: params.fetch(:outbox_message_public_id))
    if message.conversation_id &&
       !Conversation.visible_to(acting_user, workspace: @workspace).exists?(id: message.conversation_id)
      raise ActiveRecord::RecordNotFound
    end
    fields = params.expect(settlement: [:action, :error, :reason])

    result = ::Outbox::ApplySettlement.call(
      message: message,
      acting_user: acting_user,
      action: fields[:action],
      error: fields[:error],
      reason: fields[:reason]
    )
    unless result.accepted?
      status = result.refusal == :not_authorized ? :forbidden : :bad_request
      return render_error(result.refusal, "Outbox settlement refused", status: status)
    end

    msg = result.message
    render json: {
      outbox_message: {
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
      },
    }
  end
end
