module SchedulesHelper
  def schedule_title(job)
    job.name.presence || t("schedules_console.untitled")
  end

  def schedule_time(time)
    return t("schedules_console.not_set") unless time

    utc_text = time.utc.strftime("%Y-%m-%d %H:%M:%S UTC")
    content_tag(:time, utc_text, datetime: time.iso8601, title: time.utc.iso8601, data: { controller: "local-time" })
  end

  def schedule_rule(rule)
    case rule.fetch("kind")
    when "once"
      t("schedules_console.rules.once", at: Time.iso8601(rule.fetch("run_at")).utc.strftime("%Y-%m-%d %H:%M:%S UTC"))
    when "interval"
      t("schedules_console.rules.interval", seconds: rule.fetch("every_seconds"),
        at: Time.iso8601(rule.fetch("starts_at")).utc.strftime("%Y-%m-%d %H:%M:%S UTC"))
    when "daily"
      t("schedules_console.rules.daily", time: rule.fetch("local_time"), zone: rule.fetch("time_zone"))
    else
      JSON.generate(rule)
    end
  end

  def schedule_refusal(reason)
    t("schedules_console.refusals.#{reason}", default: [
      :"conversation_reading.refusals.#{reason}",
      :"work_console.error.codes.#{reason}",
      :"work_console.reasons.#{reason}",
      reason.to_s,
    ])
  end

  def schedule_list_parameters
    params.permit(:workspace_public_id, :status, :order, :limit, :return_to).to_h
  end
end
