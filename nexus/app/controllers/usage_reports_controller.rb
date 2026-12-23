class UsageReportsController < Work::BaseController
  include ReportWindowParameters

  ATTEMPTS_PER_PAGE = 20
  DEFAULT_ROLLING_DAYS = 7
  ROLLING_DAY_PRESETS = [DEFAULT_ROLLING_DAYS, 30, 90].freeze

  def show
    @workspace = selected_workspace
    @agent = if params[:agent_public_id].present?
      current_account.users.where(kind: :agent).find_by!(public_id: params.expect(:agent_public_id))
    end
    @model_filter = params.expect(:catalog_model_ref).to_s if params.key?(:catalog_model_ref)
    @return_to = return_path(params[:return_to])
    range = params.permit(:from_date, :to_date, :days, :as_of)
    @from_date, @to_date = range.values_at(:from_date, :to_date)
    from, to = report_bounds(range)
    if from && to
      load_report(from:, to:)
    else
      @range_error ||= :invalid_dates
    end
    render :show, status: :unprocessable_content if @range_error
  end

  private

    def report_bounds(range)
      if params.key?(:from_date) || params.key?(:to_date)
        return [utc_midnight(@from_date), utc_midnight(@to_date)&.tomorrow]
      end

      @rolling_days = if params.key?(:days)
        ROLLING_DAY_PRESETS.find { |days| days.to_s == range[:days] }
      else
        DEFAULT_ROLLING_DAYS
      end

      now = Time.current.in_time_zone("UTC")
      cutoff = params.key?(:as_of) ? report_time(range[:as_of]) : now
      if @rolling_days && cutoff && cutoff.year.positive? && cutoff <= now
        @rolling_as_of = cutoff.iso8601(6)
        [cutoff - @rolling_days.days, cutoff]
      else
        @range_error = :invalid_preset
        [nil, nil]
      end
    end

    def utc_midnight(value)
      date = Date.iso8601(value.to_s, Date::GREGORIAN)
      date.in_time_zone("UTC") if (1..9999).cover?(date.year) && date.iso8601 == value
    rescue Date::Error
      nil
    end

    def load_report(from:, to:)
      conversations = Conversation.visible_to(acting_user, workspace: @workspace)
      ModelUsageRollups::ConsistentRead.call do
        result = ModelUsageRollups::Analysis.call(account: current_account, conversations:, consumer: @agent,
          from:, to:, group_by: "catalog_model_ref") do |models, count, limit|
          @models_pagy, page = paginate_report(models, count:, limit:)
          page
        end
        if result.outcome == :reported
          @analysis = result.report
          @recent_attempts = recent_attempts(conversations)
        else
          @range_error = result.refusal
        end
      end
    end

    def recent_attempts(conversations)
      scope = UsageRecord.for_conversations(account: current_account, conversations:, consumer: @agent)
        .where(recorded_at: @analysis.from...@analysis.to)
      scope = scope.where(catalog_model_ref: @model_filter) if @model_filter
      count = @analysis.model_usage.totals.fetch("request_count") unless @model_filter
      ordered = scope.order(recorded_at: :desc, public_id: :desc)
        .select(:conversation_public_id, :catalog_model_ref, :recorded_at, :status, :total_tokens, :cost_amount, :cost_unit)
      @attempts_pagy, receipts = paginate_report(ordered, count:, limit: ATTEMPTS_PER_PAGE,
        page_key: "attempts_page", fragment: "recent-model-usage-heading")
      by_public_id = conversations.where(public_id: receipts.map(&:conversation_public_id))
        .select(:public_id, :title).index_by(&:public_id)

      receipts.map { |receipt| [receipt, by_public_id.fetch(receipt.conversation_public_id)] }
    end

    def paginate_report(collection, **options)
      querify = ->(query) { query["as_of"] = @rolling_as_of } if @rolling_as_of
      pagy(collection, **options, querify:)
    end
end
