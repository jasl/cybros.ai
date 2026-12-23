# @auth [MemberBearer]
class AgentAPI::V1::Workspaces::Conversations::ThreadSubscriptionsController <
      AgentAPI::V1::Workspaces::Conversations::BaseController
  include AgentAPI::V1::WorkspaceScoped

  # @oas_include
  # @summary List thread subscriptions
  # @tags Member, thread subscriptions
  # @parameter workspace_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @parameter conversation_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @response_ref (401) #/components/responses/APIError
  # @response_ref (404) #/components/responses/APIError
  # @response_ref (429) #/components/responses/APIError
  # @response_ref (500) #/components/responses/ServerError
  # @response_ref (200) #/components/responses/AgentApiV1WorkspacesConversationsThreadSubscriptionsIndex
  def index
    conversation = find_listable_conversation(@workspace)
    rows = conversation.thread_subscriptions.order(:id).to_a
    render json: { thread_subscriptions: rows.map { |sub| serialize(sub) } }
  end

  # @oas_include
  # @summary Create thread subscription
  # @tags Member, thread subscriptions
  # @parameter workspace_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @parameter conversation_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @request_body_ref #/components/requestBodies/AgentApiV1WorkspacesConversationsThreadSubscriptionsCreate
  # @response_ref (400) #/components/responses/APIError
  # @response_ref (401) #/components/responses/APIError
  # @response_ref (403) #/components/responses/APIError
  # @response_ref (404) #/components/responses/APIError
  # @response_ref (422) #/components/responses/APIError
  # @response_ref (429) #/components/responses/APIError
  # @response_ref (500) #/components/responses/ServerError
  # @response_ref (200) #/components/responses/AgentApiV1WorkspacesConversationsThreadSubscriptionsShow
  # @response_ref (201) #/components/responses/AgentApiV1WorkspacesConversationsThreadSubscriptionsShow
  def create
    conversation = find_listable_conversation(@workspace)
    unless @workspace.writable_by?(acting_user) && conversation.writable_by?(acting_user)
      return render_error(:not_authorized, "Not authorized", status: :forbidden)
    end

    fields = params.expect(thread_subscription: [:source_key, :thread_key, :mode])
    mode = fields.fetch(:mode, "active").to_s
    sub = ThreadSubscription.find_or_initialize_by(
      conversation_id: conversation.id,
      source_key: fields[:source_key].to_s.strip,
      thread_key: fields[:thread_key].to_s.strip
    )
    created = sub.new_record?
    sub.account = conversation.account
    sub.workspace = @workspace
    sub.mode = mode
    sub.stopped_at = nil
    unless sub.save
      return render_error(:validation_failed, sub.errors.full_messages.to_sentence, status: :unprocessable_entity)
    end

    render json: { thread_subscription: serialize(sub) }, status: (created ? :created : :ok)
  end

  # @oas_include
  # @summary Delete thread subscription
  # @tags Member, thread subscriptions
  # @parameter workspace_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @parameter conversation_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @parameter public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @response_ref (401) #/components/responses/APIError
  # @response_ref (403) #/components/responses/APIError
  # @response_ref (404) #/components/responses/APIError
  # @response_ref (429) #/components/responses/APIError
  # @response_ref (500) #/components/responses/ServerError
  # @response_ref (204) #/components/responses/AgentApiV1WorkspacesConversationsThreadSubscriptionsDestroy
  def destroy
    conversation = find_listable_conversation(@workspace)
    unless @workspace.writable_by?(acting_user) && conversation.writable_by?(acting_user)
      return render_error(:not_authorized, "Not authorized", status: :forbidden)
    end

    sub = conversation.thread_subscriptions.find_by!(public_id: params.fetch(:public_id))
    sub.destroy!
    head :no_content
  end

  private

    def serialize(sub)
      {
        public_id: sub.public_id,
        conversation_public_id: sub.conversation.public_id,
        source_key: sub.source_key,
        thread_key: sub.thread_key,
        mode: sub.mode,
        stopped_at: sub.stopped_at,
        created_at: sub.created_at,
      }
    end
end
