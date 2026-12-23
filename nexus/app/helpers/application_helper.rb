module ApplicationHelper
  EXPLICIT_THEMES = %w[light dark].freeze
  STATUS_TONES = {
    "active" => :success,
    "completed" => :success,
    "consumed" => :success,
    "succeeded" => :success,
    "enabled" => :success,
    "online" => :success,
    "ready" => :success,
    "passed" => :success,
    "running" => :info,
    "dispatched" => :info,
    "restoring" => :info,
    "steering" => :info,
    "needs_attention" => :warning,
    "needs_approval" => :warning,
    "awaiting_input" => :warning,
    "paused" => :warning,
    "uncertain" => :warning,
    "archiving" => :warning,
    "warning" => :warning,
    "unavailable" => :warning,
    "failed" => :error,
    "timed_out" => :error,
    "blocked" => :error,
    "revoked" => :error,
    "removed" => :error,
    "interrupted" => :error,
  }.freeze

  BADGE_TONES = {
    neutral: "bg-zinc-600/10 text-zinc-700 dark:bg-white/5 dark:text-zinc-400",
    info: "bg-blue-500/15 text-blue-700 dark:text-blue-400",
    success: "bg-green-500/15 text-green-700 dark:bg-green-500/10 dark:text-green-400",
    warning: "bg-amber-400/20 text-amber-700 dark:bg-amber-400/10 dark:text-amber-400",
    error: "bg-red-500/15 text-red-700 dark:bg-red-500/10 dark:text-red-400",
  }.freeze

  # The theme cookie is client-written UI state; anything but the two explicit
  # themes means "system" and renders no data-theme attribute.
  def explicit_theme
    value = cookies[:theme]
    value if EXPLICIT_THEMES.include?(value)
  end

  def badge_classes(on, tone:, extra: nil)
    class_names("inline-flex max-w-full items-center gap-x-1.5 rounded-md px-1.5 py-0.5 text-sm/5 font-medium sm:text-xs/5 forced-colors:outline",
      BADGE_TONES.fetch(on ? tone : :neutral), extra)
  end

  def status_badge_classes(status, extra: nil)
    badge_classes(true, tone: STATUS_TONES.fetch(status.to_s, :neutral), extra: extra)
  end

  def local_time_tag(timestamp, format: :short)
    content_tag(:time, l(timestamp, format: format), datetime: timestamp.iso8601, title: timestamp.utc.iso8601,
      data: { controller: "local-time" })
  end

  def gateway_origin_url
    options = external_url_options
    protocol = options.fetch(:protocol, request.protocol).to_s.delete_suffix("://")
    host = options.fetch(:host, request.host).to_s
    port = options[:port]
    default_port = (protocol == "https" && port == 443) || (protocol == "http" && port == 80)
    port.present? && !default_port ? "#{protocol}://#{host}:#{port}" : "#{protocol}://#{host}"
  end

  def member_display_name(user)
    user.display_name
  end

  def external_url_options
    Rails.application.routes.default_url_options.presence || {
      host: request.host,
      protocol: request.protocol,
      port: request.port,
    }
  end

  def validator_hints(messages, id: nil)
    return "" if messages.empty?

    content_tag(:div, id: id) do
      safe_join(messages.map do |message|
        content_tag(:p, message, class: "field-error body-copy mt-3 text-red-600 dark:text-red-400")
      end)
    end
  end

  # One call renders an input bound to its validation messages: the error
  # styling, aria-invalid, and the aria-describedby linkage to the hint list
  # share one id derived from the field, so the pieces cannot drift apart.
  def validated_field(form, type, method, messages, *field_arguments, described_by: nil, **options)
    invalid = messages.any?
    hint_id = form.field_id(method, :errors) if invalid

    show_error_icon = invalid && type != :select
    field = form.public_send(
      type, method, *field_arguments,
      class: class_names(type == :select ? "form-select w-full" : "form-input w-full",
        "form-input-invalid": invalid, "pe-10 sm:pe-9": show_error_icon),
      aria: { invalid: invalid.to_s, describedby: class_names(described_by, hint_id).presence },
      **options
    )
    if show_error_icon
      icon = tag.span(class: "iconify heroicons--exclamation-circle-16-solid pointer-events-none absolute end-3 top-1/2 size-5 -translate-y-1/2 text-red-500 sm:size-4 dark:text-red-400", aria: { hidden: true })
      field = tag.div(safe_join([field, icon]), class: "relative")
    end
    field + validator_hints(messages, id: hint_id)
  end
end
