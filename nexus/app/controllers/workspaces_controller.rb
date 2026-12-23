class WorkspacesController < Workspaces::BaseController
  PAGE_SIZE = 10

  def index
    scope = Workspace.data_accessible_to(Current.user)
    @archived_tab = params[:tab] == "archived"
    scope = @archived_tab ? scope.where(state: %w[archiving archived]) : scope.live
    @workspaces_pagy, @workspaces = pagy(
      :offset,
      scope.includes(:owner).order(:name, :id),
      limit: PAGE_SIZE
    )
  end

  def show
    @workspace = workspace
    @attention_tasks = Run::AvailableActions.recent_attention_tasks(user: Current.user, workspace: @workspace)
    @recent_conversations = Conversation.visible_to(Current.user, workspace: @workspace)
      .working.lifecycle_roots.unarchived
      .order(last_activity_at: :desc, public_id: :desc).limit(5)
    @recent_runs = Run.visible_to(Current.user, workspace: @workspace).where(variant_id: nil)
      .includes(turn: :conversation).order(public_id: :desc).limit(5)
  end

  def new
    @submitted_name = ""
    @submitted_access_mode = "private"
  end

  def create
    submitted = params.expect(workspace: [:name, :access_mode])
    @submitted_name = submitted[:name].to_s
    @submitted_access_mode = submitted.fetch(:access_mode, "private").to_s
    result = ::Workspaces::Create.call(
      creator: Current.user,
      name: @submitted_name,
      access_mode: @submitted_access_mode
    )

    case result.outcome
    when :created
      redirect_to workspace_path(result.workspace), status: :see_other, notice: t("workspaces.create.created")
    when :invalid
      @name_errors = result.errors.full_messages_for(:name)
      render :new, status: :unprocessable_entity
    when :invalid_access_mode
      @access_mode_errors = [t("workspaces.create.invalid_access_mode")]
      render :new, status: :unprocessable_entity
    when :not_workspace_owner
      redirect_to workspaces_path, alert: t("workspaces.not_owner")
    else
      raise "unmapped workspace outcome: #{result.outcome.inspect}"
    end
  end
end
