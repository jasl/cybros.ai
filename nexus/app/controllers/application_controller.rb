class ApplicationController < ActionController::Base
  helper_method :sidebar_nav_partial, :navigation_workspace, :workspace_switcher_choices

  include Authentication
  prepend_before_action :prevent_return_target_caching
  prepend_around_action :use_browser_locale
  # A direct-created member signs in with a conveyed temporary password;
  # until it is changed only the password page and logout are reachable.
  # Controllers on that allowlist skip this action.
  before_action :require_completed_password_change

  include Pagy::Method
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  private

    def use_browser_locale(&action)
      locale = cookies[:locale]
      locale = browser_accept_locale unless I18n.locale_available?(locale)
      I18n.with_locale(locale, &action)
    end

    def browser_accept_locale
      header = request.headers["Accept-Language"].to_s[0, 256]
      candidates = header.split(",").each_with_index.filter_map do |entry, index|
        tag, *parameters = entry.strip.downcase.split(";")
        next if tag.blank?

        weight = 1.0
        parameters.each do |param|
          key, value = param.strip.split("=", 2)
          if key == "q"
            parsed = Float(value.to_s, exception: false)
            weight = parsed ? parsed.clamp(0.0, 1.0) : 0.0
          end
        end
        [tag, weight, index] if weight.positive?
      end
      candidates.sort_by! { |_tag, weight, index| [-weight, index] }
      candidates.each do |tag, _weight, _index|
        return :"zh-CN" if tag == "zh" || tag.start_with?("zh-cn", "zh-hans", "zh-sg")
        return :en if tag == "en" || tag.start_with?("en-")
      end
      I18n.default_locale
    end

    # Return targets can carry authorization context through sign-in and the
    # password gate. Keep them out of caches; the configured referrer policy
    # prevents cross-origin disclosure without breaking native form posts.
    def prevent_return_target_caching
      no_store if return_to_url
    end

    def require_completed_password_change
      if authenticated? && Current.identity&.password_change_required?
        if (return_to = resumable_request_url)
          redirect_to settings_password_path(return_to: return_to), notice: t("sessions.password_change_required")
        else
          redirect_to settings_password_path, notice: t("sessions.password_change_required")
        end
      end
    end

    # The console shell renders one drawer layout with a contextual sidebar:
    # workspace-scoped pages pivot to that workspace's navigation, and the
    # admin area overrides this with its back-link variant.
    def sidebar_nav_partial
      navigation_workspace ? "layouts/shared/workspace_nav" : "layouts/shared/console_nav"
    end

    def navigation_workspace
      return @navigation_workspace if defined?(@navigation_workspace)

      @navigation_workspace = resolve_navigation_workspace
    end

    def resolve_navigation_workspace
      return @workspace if @workspace
      return @conversation.workspace if @conversation
      return @run.workspace if @run
      return @collection.workspace || @collection.conversation&.workspace if @collection

      case @owner_scope
      when :workspace then @owner
      when :conversation then @owner&.workspace
      else nil
      end
    end

    def workspace_switcher_choices
      return [] unless Current.user && navigation_workspace

      @workspace_switcher_choices ||= Workspace.data_accessible_to(Current.user)
        .browsable.order(:name, :public_id).limit(20).to_a
    end

    # Pagy merges GET and POST by default. Pagination links are navigations,
    # so they carry only the original query string and never form-body data.
    def pagy(paginator = :offset, collection, **options)
      super(
        paginator,
        collection,
        **options,
        request: {
          base_url: request.base_url,
          path: request.path,
          params: request.query_parameters,
          cookie: request.cookies["pagy"],
        }
      )
    end
end
