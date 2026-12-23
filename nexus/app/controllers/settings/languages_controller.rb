class Settings::LanguagesController < Settings::BaseController
  allow_uninitialized_access only: :update
  allow_unauthenticated_access only: :update
  skip_before_action :require_completed_password_change, only: :update

  def update
    locale = params.expect(:locale).to_s
    return head :unprocessable_entity unless I18n.locale_available?(locale)

    cookies.permanent[:locale] = { value: locale, httponly: true, secure: request.ssl?, same_site: :lax }
    redirect_to return_to_url || default_return_path, status: :see_other
  end

  private

    def default_return_path
      return settings_path if authenticated?

      Account.none? ? setup_path : new_session_path
    end
end
