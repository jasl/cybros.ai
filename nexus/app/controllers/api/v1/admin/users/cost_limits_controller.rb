# @auth [PlatformBearer, BrowserSession]
class API::V1::Admin::Users::CostLimitsController < API::V1::Admin::BaseController
  # @oas_include
  # @summary Update user cost limit
  # @tags Platform, admin users
  # @parameter user_public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @request_body_ref #/components/requestBodies/ApiV1CostLimitUpdate
  # @response_ref (400) #/components/responses/APIError
  # @response_ref (401) #/components/responses/APIError
  # @response_ref (403) #/components/responses/APIError
  # @response_ref (404) #/components/responses/APIError
  # @response_ref (409) #/components/responses/APIError
  # @response_ref (422) #/components/responses/APIError
  # @response_ref (429) #/components/responses/APIError
  # @response_ref (500) #/components/responses/ServerError
  # @response_ref (200) #/components/responses/ApiV1AdminUsersShow
  def update
    target = Current.account.users.members.where(kind: :human).includes(:identity).find_by!(public_id: params.fetch(:user_public_id))
    if target.owner? && !Current.user.owner?
      return render_error(:installation_owner_protected, "Only the installation owner can change the owner's cost limit", status: :forbidden)
    end

    fields = params.permit(cost_limit: [:amount, :period]).fetch(:cost_limit) do
      raise APIErrors::ParameterInvalid, :cost_limit
    end
    result = Users::UpdateCostLimit.call(
      user: target,
      cost_limit: fields[:amount],
      cost_limit_period: fields[:period]
    )
    case result.outcome
    when :updated
      summary = Users::UsageSummary.for_user(result.user)
      render json: { user: API::UserQuotaPresenter.full(result.user, summary: summary) }
    when :not_active
      render_error(:user_not_active, "User is removed", status: :conflict)
    when :cost_unit_unconfigured
      render_error(:cost_unit_unconfigured, "Account cost unit must be configured first", status: :unprocessable_entity)
    else
      render_error(:validation_failed, result.user.errors.full_messages.to_sentence, status: :unprocessable_entity)
    end
  end
end
