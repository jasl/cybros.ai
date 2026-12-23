class Workspaces::SettingsController < Workspaces::BaseController
  before_action :ensure_manageable, only: :update

  def show
    @workspace = workspace
  end

  def update
    @workspace = workspace
    submitted = params.expect(workspace: [:name, :metadata, :lock_version])
    @submitted_name = submitted[:name].to_s
    @submitted_lock_version = submitted[:lock_version].to_i

    changes = { name: @submitted_name }
    if submitted.key?(:metadata)
      @submitted_metadata = submitted[:metadata].to_s
      begin
        changes[:metadata] = JSON.parse(@submitted_metadata)
      rescue JSON::ParserError
        @metadata_errors = [t("workspaces.update.metadata_invalid_json")]
      end
    end

    if @metadata_errors
      refresh_workspace_and_render_settings(status: :unprocessable_entity)
    else
      update_workspace(changes)
    end
  end

  private

    def update_workspace(changes)
      result = ::Workspaces::Update.call(
        workspace: @workspace, by: Current.user, lock_version: @submitted_lock_version, **changes
      )

      case result.outcome
      when :updated
        redirect_to workspace_settings_path(@workspace), status: :see_other, notice: t("workspaces.update.updated")
      when :invalid
        @name_errors = result.errors.full_messages_for(:name)
        @metadata_errors = result.errors.full_messages_for(:metadata)
        refresh_workspace_and_render_settings(status: :unprocessable_entity)
      when :stale_object
        flash.now[:alert] = t("workspaces.changed_elsewhere")
        refresh_workspace_and_render_settings(status: :conflict, refresh_lock_version: true)
      when :workspace_not_active
        redirect_to workspace_settings_path(@workspace), status: :see_other, alert: t("workspaces.not_active")
      when :not_workspace_owner
        redirect_to workspace_path(@workspace), alert: t("workspaces.not_owner")
      when :not_found
        raise ActiveRecord::RecordNotFound
      else
        raise "unmapped workspace outcome: #{result.outcome.inspect}"
      end
    end

    # Invalid input keeps its attempted CAS so a concurrent winner is never
    # silently adopted; only a surfaced stale response advances it.
    def refresh_workspace_and_render_settings(status:, refresh_lock_version: false)
      @workspace.reload
      if refresh_lock_version
        @submitted_lock_version = @workspace.lock_version
      end
      render :show, status: status
    end
end
