# @auth [MemberBearer]
class AgentAPI::V1::Workspaces::TriggersController < AgentAPI::V1::Workspaces::BaseController
  include AgentAPI::V1::WorkspaceScoped

  # @oas_include
  # @summary Ingest external trigger
  # @tags Member, triggers
  # @parameter workspace_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @request_body_ref #/components/requestBodies/AgentApiV1WorkspacesTriggersCreate
  # @response_ref (400) #/components/responses/APIError
  # @response_ref (401) #/components/responses/APIError
  # @response_ref (403) #/components/responses/APIError
  # @response_ref (404) #/components/responses/APIError
  # @response_ref (409) #/components/responses/APIError
  # @response_ref (422) #/components/responses/APIError
  # @response_ref (429) #/components/responses/APIError
  # @response_ref (500) #/components/responses/ServerError
  # @response_ref (200) #/components/responses/AgentApiV1WorkspacesTriggersCreate
  # @response_ref (201) #/components/responses/AgentApiV1WorkspacesTriggersCreate
  def create
    fields = params.expect(trigger: [
      :source_key, :external_id, :thread_key, :text, :actor_id, :actor_kind,
      :addressed, :delivery_mode, :router_conversation_public_id, :model, payload: {},
    ])
    router = if fields[:router_conversation_public_id].present?
      Conversation.visible_to(acting_user, workspace: @workspace)
        .find_by!(public_id: fields[:router_conversation_public_id].to_s)
    end

    result = ::Triggers::Ingest.call(
      workspace: @workspace,
      acting_user: acting_user,
      source_key: fields[:source_key],
      external_id: fields[:external_id],
      thread_key: fields[:thread_key],
      text: fields[:text],
      actor_id: fields[:actor_id],
      actor_kind: fields.fetch(:actor_kind, "human"),
      addressed: ActiveModel::Type::Boolean.new.cast(fields.fetch(:addressed, false)),
      delivery_mode: fields[:delivery_mode],
      payload: fields[:payload]&.to_h || {},
      router_conversation: router,
      model: fields[:model]
    )

    unless result.accepted?
      return render_error(:parameter_invalid, "Invalid trigger parameters", status: :bad_request) if result.refusal == :parameter_invalid

      return render_refusal(result.refusal)
    end

    disposition = result.trigger.visible_disposition(acting_user)
    status_code = result.duplicate? ? :ok : :created
    render json: {
      outcome: result.outcome.to_s,
      trigger: serialize_trigger(result.trigger, disposition),
      fanned_out_conversation_public_ids: disposition.fetch("owned_by") + disposition.fetch("context_to"),
      routed_conversation_public_id: disposition["routed_to"],
    }, status: status_code
  end

  private

    def serialize_trigger(trigger, disposition)
      {
        public_id: trigger.public_id,
        source_key: trigger.source_key,
        external_id: trigger.external_id,
        thread_key: trigger.thread_key,
        actor_id: trigger.actor_id,
        actor_kind: trigger.actor_kind,
        addressed: trigger.addressed,
        disposition: disposition,
        created_at: trigger.created_at,
      }
    end
end
