# The default list is the working surface: unarchived, top-level (followers
# surface through their parent, the bin has its own view), never a side
# (`?side=1` lists sides only; any other value is the default). Show stays
# browsable for archived rows; tombstones conceal as absence everywhere.
# @auth [MemberBearer]
class AgentAPI::V1::Workspaces::ConversationsController <
      AgentAPI::V1::Workspaces::BaseController
  include AgentAPI::ConversationListing
  include AgentAPI::V1::WorkspaceScoped
  include AgentAPI::MemoryContextParameters

  SIDE_FLAG = "1".freeze

  # @oas_include
  # @summary List conversations
  # @tags Member, conversations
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
  # @response_ref (200) #/components/responses/AgentApiV1WorkspacesConversationsIndex
  def index
    scope = Conversation.visible_to(acting_user, workspace: @workspace)
      .unarchived.lifecycle_roots
      .includes(:active_turn, :answering_user, :workspace)
    scope = params[:side] == SIDE_FLAG ? scope.sides : scope.working
    render_conversation_list(filter_conversation_answerer(scope))
  end

  # @oas_include
  # @summary Read conversations
  # @tags Member, conversations
  # @parameter public_id(path) [!String] Public UUIDv7. format: (uuid)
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
  # @response_ref (200) #/components/responses/AgentApiV1WorkspacesConversationsShow
  def show
    conversation = find_listable_conversation(@workspace, param: :public_id)

    render json: { conversation: AgentAPI::ConversationPresenter.full(conversation, acting_user: acting_user) }
  end

  # @oas_include
  # @summary Create conversations
  # @tags Member, conversations
  # @parameter workspace_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @parameter_ref #/components/parameters/IdempotencyKey
  # @request_body_ref #/components/requestBodies/AgentApiV1WorkspacesConversationsCreate
  # @response_ref (400) #/components/responses/APIError
  # @response_ref (401) #/components/responses/APIError
  # @response_ref (403) #/components/responses/APIError
  # @response_ref (404) #/components/responses/APIError
  # @response_ref (409) #/components/responses/APIError
  # @response_ref (413) #/components/responses/APIError
  # @response_ref (422) #/components/responses/APIError
  # @response_ref (429) #/components/responses/APIError
  # @response_ref (500) #/components/responses/ServerError
  # @response_ref (201) #/components/responses/AgentApiV1WorkspacesConversationsCreate
  def create
    create_conversation
  end

  # @oas_include
  # @summary Import conversation history
  # @tags Member, conversations
  # @parameter workspace_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @parameter_ref #/components/parameters/IdempotencyKey
  # @request_body_ref #/components/requestBodies/ConversationHistoryImport
  # @response_ref (400) #/components/responses/APIError
  # @response_ref (401) #/components/responses/APIError
  # @response_ref (403) #/components/responses/APIError
  # @response_ref (404) #/components/responses/APIError
  # @response_ref (409) #/components/responses/APIError
  # @response_ref (413) #/components/responses/APIError
  # @response_ref (422) #/components/responses/APIError
  # @response_ref (429) #/components/responses/APIError
  # @response_ref (500) #/components/responses/ServerError
  # @response_ref (201) #/components/responses/AgentApiV1WorkspacesConversationsCreate
  def import_history
    unless Hash.try_convert(request.parameters.fetch("conversation", {}))
      raise APIErrors::ParameterInvalid, :conversation
    end
    raw = Array.try_convert(params[:history])
    raise APIErrors::ParameterInvalid, :history unless raw
    return render_refusal(:content_items_too_many) if raw.size > ::Conversations::HistoryImport::MAX_TURNS

    rows = params.slice(:history).permit(history: [[:role, :content, :prompt, :visibility, :created_at, :status]]).fetch(:history)
    # Strong Parameters drops non-object rows and nonpermitted fields.
    unless rows.size == raw.size && rows.zip(raw).all? { |row, original| row.keys.sort == original.keys.sort }
      raise APIErrors::ParameterInvalid, :history
    end
    history = rows.map(&:to_h)
    return render_refusal(:content_too_large) unless Nexus::SizeBounds.json_within?(:snapshot_bound, history)

    create_conversation(history: history)
  rescue ::Conversations::HistoryImport::Invalid => error
    render_refusal(error.code)
  end

  # @oas_include
  # @summary Update conversations
  # @tags Member, conversations
  # @parameter public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @parameter workspace_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @request_body_ref #/components/requestBodies/AgentApiV1WorkspacesConversationsUpdate
  # @response_ref (400) #/components/responses/APIError
  # @response_ref (401) #/components/responses/APIError
  # @response_ref (403) #/components/responses/APIError
  # @response_ref (404) #/components/responses/APIError
  # @response_ref (409) #/components/responses/APIError
  # @response_ref (413) #/components/responses/APIError
  # @response_ref (422) #/components/responses/APIError
  # @response_ref (429) #/components/responses/APIError
  # @response_ref (500) #/components/responses/ServerError
  # @response_ref (200) #/components/responses/AgentApiV1WorkspacesConversationsUpdate
  def update
    conversation = find_listable_conversation(@workspace, param: :public_id)
    return unless authorize_writable(conversation)
    return unless reject_explicit_nulls(:conversation, %i[metadata])

    fields = params.expect(conversation: [:title, :cost_limit, :lock_version, { metadata: {} }])
    lock_version = lock_version_from(fields)
    changes = {}
    changes[:title] = fields[:title].to_s.strip.presence if fields.key?(:title)
    changes[:metadata] = fields[:metadata].to_h if fields.key?(:metadata)
    changes[:cost_limit] = fields[:cost_limit] if fields.key?(:cost_limit)
    # Archive lets accepted work finish. Its cost guard remains adjustable
    # without reopening ordinary content edits or independent input.
    if conversation.archived? && changes.keys != [:cost_limit]
      return render_error(:conversation_archived,
        "Refused: conversation_archived", status: :conflict)
    end
    if changes.empty?
      return render_error(:validation_failed,
        "Provide title, metadata or cost_limit to update", status: :unprocessable_entity)
    end

    result = ::Conversations::Update.call(conversation: conversation, lock_version: lock_version, changes: changes)
    if result.accepted?
      render json: { conversation: AgentAPI::ConversationPresenter.full(conversation, acting_user: acting_user) }
    else
      render_refused(result)
    end
  end

  # @oas_include
  # @summary Destroy conversations
  # @tags Member, conversations
  # @parameter public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @parameter workspace_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @response_ref (204) #/components/responses/AgentApiV1WorkspacesConversationsDestroy
  # @response_ref (400) #/components/responses/APIError
  # @response_ref (401) #/components/responses/APIError
  # @response_ref (403) #/components/responses/APIError
  # @response_ref (404) #/components/responses/APIError
  # @response_ref (409) #/components/responses/APIError
  # @response_ref (413) #/components/responses/APIError
  # @response_ref (422) #/components/responses/APIError
  # @response_ref (429) #/components/responses/APIError
  # @response_ref (500) #/components/responses/ServerError
  def destroy
    conversation = find_listable_conversation(@workspace, param: :public_id)
    return unless authorize_writable(conversation)

    result = ::Conversations::Tombstone.call(conversation: conversation)

    if result.accepted?
      head :no_content
    else
      render_refusal(result.outcome)
    end
  end

  private

    def create_conversation(history: nil)
      key = required_idempotency_key
      return if performed?

      return unless reject_explicit_nulls(:conversation, %i[metadata])

      envelope = create_envelope
      envelope["history"] = history if history
      return unless principals_distinct(envelope["access"])

      outcome = IdempotencyReceipt::Idempotent.call(
        account: current_account,
        workspace: @workspace,
        acting_user: acting_user,
        operation: :conversation_create,
        idempotency_key: key,
        request_digest: IdempotencyReceipt.digest_for(
          operation: :conversation_create, envelope: envelope
        ),
      ) do
        result = ::Conversations::Create.call(::Conversations::Create::Command.new(
          workspace: @workspace,
          creating_user: acting_user,
          title: envelope["title"],
          cost_limit: envelope["cost_limit"],
          metadata: envelope["metadata"],
          billing_subject: envelope["billing_subject"],
          default_runner_executor_public_id: envelope["default_runner_executor_public_id"],
          answering_user_public_id: envelope["answering_user_public_id"],
          access: envelope["access"],
          memory_context: envelope["memory_context"],
        ))
        case result.outcome
        when :accepted
          ::Conversations::HistoryImport.call(result.value, history) if history
          IdempotencyReceipt::Idempotent::Success.new(
            status: 201,
            body: { conversation: AgentAPI::ConversationPresenter.full(result.value, acting_user: acting_user) },
            host: result.value,
          )
        else
          result
        end
      end

      # Replay renders only through the caller's current scope: a tombstone
      # — or a level of `none` — conceals it like absence.
      render_idempotent_outcome(outcome) do |receipt|
        Conversation.visible_to(acting_user, workspace: @workspace).exists?(id: receipt.host_id)
      end
    end

    # Fetch-then-permit, not `expect`: a body with no typed fields is an
    # untitled conversation — the ordinary case — and `expect` 400s it. The
    # Idempotency-Key is the real gate; the envelope is optional decoration.
    def create_envelope
      fields = params.fetch(:conversation, {})
        .permit(:title, :cost_limit, :billing_subject, :default_runner_executor_public_id, :answering_user_public_id, metadata: {},
          access: [:default, { entries: [:user_public_id, :handle, :level] }])
      {
        "title" => fields[:title],
        "cost_limit" => fields[:cost_limit],
        "billing_subject" => fields[:billing_subject],
        "metadata" => fields[:metadata]&.to_h || {},
        # The named runner and the named answerer are part of the request:
        # a replay naming another is the family's envelope mismatch.
        "default_runner_executor_public_id" => fields[:default_runner_executor_public_id],
        "answering_user_public_id" => fields[:answering_user_public_id],
        # THE ACCESS CARRIER rides the envelope too, in the request's own
        # entry order: array order is request identity on this surface,
        # so a re-ordered replay is a different request — and cannot
        # corrupt. Absent is nil, the one canonical absence.
        "access" => access_envelope(fields[:access]),
        "memory_context" => memory_context_parameter(params.fetch(:conversation, ActionController::Parameters.new)),
      }
    end

    def access_envelope(fields)
      return nil if fields.nil?

      {
        "default" => fields[:default],
        # Each entry as the caller spelled its principal — `user_public_id`
        # or `handle`; the spelling is part of the request.
        "entries" => Array(fields[:entries]).map do |entry|
          { "user_public_id" => entry[:user_public_id], "handle" => entry[:handle], "level" => entry[:level] }.compact
        end,
      }
    end

    # A principal named twice — by either spelling, so resolved — is
    # refused by name BEFORE the digest: the unique index would answer it
    # as a 500 inside the receipt wrapper, and no receipt should ever be
    # digested against a request that can never be admitted. The service
    # refuses it too, for every other caller; this is the boundary's own
    # answer.
    def principals_distinct(access)
      entries = Array(access&.fetch("entries"))
      return true unless ::Conversations::AccessPrincipals.repeated_principal?(
        account_id: current_account.id, entries: entries
      )

      render_error(:principal_not_eligible, "Refused: principal_not_eligible", status: :unprocessable_entity)
      false
    end
end
