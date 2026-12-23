# @auth [MemberBearer]
class AgentAPI::V1::Workspaces::Triggers::HandbacksController < AgentAPI::V1::Workspaces::BaseController
  include AgentAPI::V1::WorkspaceScoped

  # @oas_include
  # @summary Hand back trigger from conversation
  # @tags Member, triggers
  # @parameter workspace_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @parameter trigger_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @request_body_ref #/components/requestBodies/AgentApiV1WorkspacesTriggersHandbacksCreate
  # @response_ref (400) #/components/responses/APIError
  # @response_ref (401) #/components/responses/APIError
  # @response_ref (403) #/components/responses/APIError
  # @response_ref (404) #/components/responses/APIError
  # @response_ref (409) #/components/responses/APIError
  # @response_ref (422) #/components/responses/APIError
  # @response_ref (429) #/components/responses/APIError
  # @response_ref (500) #/components/responses/ServerError
  # @response_ref (200) #/components/responses/AgentApiV1WorkspacesTriggersHandbacksCreate
  def create
    trigger = ExternalTrigger.where(workspace_id: @workspace.id)
      .find_by!(public_id: params.fetch(:trigger_public_id))
    fields = params.expect(handback: [:conversation_public_id, :reason, :router_conversation_public_id, :model])
    conversation = Conversation.visible_to(acting_user, workspace: @workspace)
      .find_by!(public_id: fields[:conversation_public_id].to_s)
    router = if fields[:router_conversation_public_id].present?
      Conversation.visible_to(acting_user, workspace: @workspace)
        .find_by!(public_id: fields[:router_conversation_public_id].to_s)
    end

    result = ::Triggers::Handback.call(
      trigger: trigger,
      conversation: conversation,
      acting_user: acting_user,
      reason: fields[:reason],
      router_conversation: router,
      model: fields[:model]
    )
    unless result.accepted?
      return render_error(:parameter_invalid, "Invalid handback parameters", status: :bad_request) if result.refusal == :parameter_invalid

      return render_refusal(result.refusal)
    end

    render json: { queued: result.queued, disposition: result.trigger.visible_disposition(acting_user) }
  end
end
