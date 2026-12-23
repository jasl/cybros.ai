class Agents::ConfigurationsController < Agents::BaseController
  def show
    prepare_configuration
  end

  def update
    target = agent
    mode = params.expect(configuration: [:approval_mode]).fetch(:approval_mode).to_s.presence
    updated = target.with_lock do
      raise ActiveRecord::RecordNotFound if target.erased? || target.steward_id != Current.user.id
      return head :forbidden unless target.active?

      target.update(approval_mode: mode)
    end

    if updated
      redirect_to agent_configuration_path(target), notice: t("agent_resources.configuration.approval_saved"), status: :see_other
    else
      @approval_errors = target.errors.full_messages_for(:approval_mode)
      prepare_configuration
      render :show, status: :unprocessable_entity
    end
  end

  private

    def prepare_configuration
      @agent = Users::AgentConfigurationSnapshot.read(
        scope: Current.user.stewarded_agents.where(public_id: params[:agent_public_id]))
      @declaration = API::AgentPresenter.configuration(@agent, measured_at: Time.current)
    end
end
