# @auth [PlatformBearer, BrowserSession]
class API::V1::Agents::CostLimitsController < API::V1::BaseController
  include API::V1::AgentReading

  before_action :load_readable_agent

  # @oas_include
  # @summary Update agent cost limit
  # @tags Platform, agents
  # @parameter agent_id(path) [!String] Public UUIDv7. format: (uuid)
  # @request_body_ref #/components/requestBodies/ApiV1CostLimitUpdate
  # @response_ref (400) #/components/responses/APIError
  # @response_ref (401) #/components/responses/APIError
  # @response_ref (404) #/components/responses/APIError
  # @response_ref (409) #/components/responses/APIError
  # @response_ref (422) #/components/responses/APIError
  # @response_ref (429) #/components/responses/APIError
  # @response_ref (500) #/components/responses/ServerError
  # @response_ref (200) #/components/responses/ApiV1AdminUsersShow
  def update
    fields = params.permit(cost_limit: [:amount, :period]).fetch(:cost_limit) do
      raise APIErrors::ParameterInvalid, :cost_limit
    end
    result = Users::UpdateCostLimit.call(
      user: @agent,
      cost_limit: fields[:amount],
      cost_limit_period: fields[:period]
    )
    case result.outcome
    when :updated
      summary = Users::UsageSummary.for_user(result.user)
      render json: { user: API::UserQuotaPresenter.full(result.user, summary: summary) }
    when :not_active
      render_error(:user_not_active, "Agent is removed", status: :conflict)
    when :cost_unit_unconfigured
      render_error(:cost_unit_unconfigured, "Account cost unit must be configured first", status: :unprocessable_entity)
    else
      render_error(:validation_failed, result.user.errors.full_messages.to_sentence, status: :unprocessable_entity)
    end
  end
end
