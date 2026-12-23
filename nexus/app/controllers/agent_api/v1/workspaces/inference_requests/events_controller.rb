# @auth [MemberBearer]
class AgentAPI::V1::Workspaces::InferenceRequests::EventsController <
      AgentAPI::V1::Workspaces::BaseController
  include AgentAPI::V1::WorkspaceScoped

  self.caller_rate_limit = 6000

  DEFAULT_LIMIT = 100
  MAX_LIMIT = 200

  # @oas_include
  # @summary List events
  # @tags Member, events
  # @parameter inference_request_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @parameter workspace_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @response_ref (400) #/components/responses/APIError
  # @response_ref (401) #/components/responses/APIError
  # @response_ref (403) #/components/responses/APIError
  # @response_ref (404) #/components/responses/APIError
  # @response_ref (409) #/components/responses/APIError
  # @response_ref (413) #/components/responses/APIError
  # @response_ref (422) #/components/responses/APIError
  # @response_ref (429) #/components/responses/APIError
  # @response_ref (500) #/components/responses/ServerError
  # @response_ref (200) #/components/responses/AgentApiV1WorkspacesInferenceRequestsEventsIndex
  def index
    inference_request = InferenceRequest.where(workspace_id: @workspace.id).listable
      .find_by!(public_id: params.fetch(:inference_request_public_id))

    items = inference_request.event_items
      .after_sequence(after_sequence)
      .order(:sequence)
      .limit(limit)
      .to_a
    items.each { |item| item.association(:host).target = inference_request }

    render json: {
      events: items.map { |item| EventItem::PublicProjection.render(item) },
      pagination: {
        next_after: items.last && EventItem::ReplayCursor.encode(items.last.sequence, host_type: "InferenceRequest"),
        watermark: inference_request.event_items.maximum(:sequence).to_i,
      },
    }
  end

  private

    def after_sequence = cursor_param(EventItem::ReplayCursor::InferenceRequest, :after)

    def limit = limit_param(default: DEFAULT_LIMIT, max: MAX_LIMIT)
end
