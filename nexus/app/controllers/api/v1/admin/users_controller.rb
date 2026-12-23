# @auth [PlatformBearer, BrowserSession]
class API::V1::Admin::UsersController < API::V1::Admin::BaseController
  include AgentAPI::KeysetPagination

  # @oas_include
  # @summary List users with usage and cost limits
  # @tags Platform, admin users
  # @response_ref (400) #/components/responses/APIError
  # @response_ref (401) #/components/responses/APIError
  # @response_ref (403) #/components/responses/APIError
  # @response_ref (429) #/components/responses/APIError
  # @response_ref (500) #/components/responses/ServerError
  # @response_ref (200) #/components/responses/ApiV1AdminUsersIndex
  def index
    scope = Current.account.users.members.where(kind: :human).includes(:identity)
    page = keyset_page(scope, columns: { public_id: :uuid })
    summaries = Users::UsageSummary.for_users(page.records, account: Current.account)
    render json: {
      users: page.records.map { |user| API::UserQuotaPresenter.full(user, summary: summaries.fetch(user.public_id)) },
      pagination: { next_after: page.next_after },
    }
  end

  # @oas_include
  # @summary Read user with usage and cost limit
  # @tags Platform, admin users
  # @parameter public_id(path) [!String] Public UUIDv7. format: (uuid)
  # @response_ref (401) #/components/responses/APIError
  # @response_ref (403) #/components/responses/APIError
  # @response_ref (404) #/components/responses/APIError
  # @response_ref (429) #/components/responses/APIError
  # @response_ref (500) #/components/responses/ServerError
  # @response_ref (200) #/components/responses/ApiV1AdminUsersShow
  def show
    target = Current.account.users.members.where(kind: :human).includes(:identity).find_by!(public_id: params.fetch(:public_id))
    summary = Users::UsageSummary.for_user(target)
    render json: { user: API::UserQuotaPresenter.full(target, summary: summary) }
  end
end
