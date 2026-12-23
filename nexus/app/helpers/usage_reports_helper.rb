module UsageReportsHelper
  def analysis_datetime_value(time)
    time&.in_time_zone("UTC")&.iso8601&.delete_suffix("Z")
  end

  def analysis_amount(counters, cost_unit:)
    if counters.fetch("amount_sample_count").zero?
      t("usage_analysis.no_amount_samples")
    else
      usage_cost_amount(counters.fetch("cost_amount"), cost_unit:)
    end
  end

  def usage_cost_label(amount_str, cost_unit:)
    unit = cost_unit.presence
    unit ? "#{number_with_delimiter(amount_str)} #{unit}" : number_with_delimiter(amount_str)
  end

  def usage_cost_amount(amount_str, cost_unit:)
    tag.span usage_cost_label(amount_str, cost_unit:), class: "inline-block max-w-full tabular-nums wrap-anywhere"
  end

  def cost_limit_label(summary, cost_unit:)
    return t("admin.users.cost_limits.unlimited") if summary.cost_limit.nil?

    period = t("admin.users.cost_limits.periods.#{summary.cost_limit_period}")
    "#{usage_cost_label(summary.cost_limit, cost_unit: cost_unit)} (#{period})"
  end

  def cost_limit_remaining_amount(summary)
    return nil if summary.cost_limit.nil?

    remaining = BigDecimal(summary.cost_limit) - BigDecimal(summary.quota_spent_amount)
    [remaining, BigDecimal(0)].max.to_s("F")
  end

  def cost_limit_percent_used(summary)
    return 0 if summary.cost_limit.nil?

    limit = BigDecimal(summary.cost_limit)
    return 100 if limit.zero?

    ((BigDecimal(summary.quota_spent_amount) / limit) * 100).round.clamp(0, 100)
  end
end
