require "test_helper"

class UsageReportsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:member)
    @window = { from: "2026-10-10T12:15:30.123456Z", to: "2026-10-12T12:15:30.654321Z" }
    @conversation = Conversation.create!(workspace: workspaces(:shared), creating_user: users(:member),
      answering_user: users(:agent), title: "Model comparison")
  end

  test "work usage defaults to the rolling last seven days and offers scoped evidence download" do
    travel_to Time.utc(2026, 10, 12, 12, 15, 30) do
      record_attempt(recorded_at: 1.day.ago, total_tokens: 12)
      get usage_path, params: @window.merge(workspace_public_id: workspaces(:shared).public_id, provider_id: "missing")
      assert_response :success
      assert_select "h1", text: "Work usage"
      assert_select "section[aria-labelledby='usage-heading'] dl dt", text: "Model requests" do |labels|
        assert_equal "1", labels.sole.next_element.text
      end
      assert_select "section[aria-labelledby='usage-heading'] dl dt", text: "Recorded cost" do |labels|
        assert_equal "Not available", labels.sole.next_element.text
      end
      assert_select "#usage-period", text: /Last 7 days/
      assert_select "nav[aria-label='Date range presets'] a", count: 3
      assert_select "nav[aria-label='Date range presets'] a[aria-current='true'][aria-label='Last 7 days']", text: "7 days"
      assert_select "form[action=?]", usage_path do
        assert_select "input[type='date'][name='from_date']:not([value])"
        assert_select "input[type='date'][name='to_date']:not([value])"
      end
      assert_select "form[action=?]", usage_export_path do
        assert_select "input[name='workspace_public_id'][value=?]", workspaces(:shared).public_id
        assert_select "input[name='from'][value='2026-10-05T12:15:30.000000Z']"
        assert_select "input[type='datetime-local'][id='from_datetime'][value='2026-10-05T12:15:30'][step='1']"
        assert_select "input[name='to'][value='2026-10-12T12:15:30.000000Z']"
      end
      assert_select "table[aria-labelledby='recent-model-usage-heading'] tbody tr", count: 1 do
        assert_select "td:nth-child(2)", text: "dev/text"
        assert_select "td:nth-child(5)", text: "12"
        assert_select "td:nth-child(6)", text: "Not available"
      end
    end
  end

  test "each rolling preset sets the window for the summary, breakdown, attempts and export" do
    travel_to Time.utc(2026, 10, 12, 12, 15, 30) do
      record_attempt(recorded_at: 7.days.ago, catalog_model_ref: "dev/recent")
      record_attempt(recorded_at: 30.days.ago, catalog_model_ref: "dev/month")
      record_attempt(recorded_at: 90.days.ago, catalog_model_ref: "dev/quarter")
      record_attempt(recorded_at: 90.days.ago - 1.second, catalog_model_ref: "dev/older")
      record_attempt(recorded_at: Time.current, catalog_model_ref: "dev/after")

      { 7 => %w[dev/recent], 30 => %w[dev/recent dev/month], 90 => %w[dev/recent dev/month dev/quarter] }.each do |days, models|
        get usage_path, params: { days: }

        assert_response :success
        assert_select "#usage-period", text: /Last #{days} days/
        assert_select "nav[aria-label='Date range presets'] a[aria-current='true'][aria-label='Last #{days} days']", text: "#{days} days"
        assert_select "section[aria-labelledby='usage-heading'] dl dt", text: "Model requests" do |labels|
          assert_equal models.size.to_s, labels.sole.next_element.text
        end
        assert_select "table[aria-labelledby='model-breakdown-heading'] tbody tr td:first-child a", count: models.size do |links|
          assert_equal models.sort, links.map { |link| link.text.strip }.sort
        end
        assert_select "table[aria-labelledby='recent-model-usage-heading'] tbody tr td:nth-child(2)" do |cells|
          assert_equal models, cells.map { |cell| cell.text.strip }
        end
        assert_select "form[action=?] input[name='from'][value=?]", usage_export_path, days.days.ago.utc.iso8601(6)
        assert_select "form[action=?] input[name='to'][value=?]", usage_export_path, Time.current.utc.iso8601(6)
      end
    end
  end

  test "the summary, breakdown, attempts and export use the same inclusive UTC dates" do
    travel_to Time.utc(2026, 10, 12) do
      start = Time.utc(2026, 9, 29)
      finish = Time.utc(2026, 10, 1)
      record_attempt(recorded_at: start - 1.second, catalog_model_ref: "dev/before")
      record_attempt(recorded_at: start, total_tokens: 12)
      record_attempt(recorded_at: finish - 1.second, total_tokens: 30)
      record_attempt(recorded_at: finish, catalog_model_ref: "dev/after")

      dates = { from_date: "2026-09-29", to_date: "2026-09-30" }
      get usage_path, params: dates

      assert_response :success
      assert_select "#usage-period", text: "September 29, 2026 to September 30, 2026 (UTC)"
      assert_select "nav[aria-label='Date range presets'] a[aria-current='true']", count: 0
      assert_select "section[aria-labelledby='usage-heading'] dl dt", text: "Tokens" do |labels|
        assert_equal "42", labels.sole.next_element.text
      end
      assert_select "table[aria-labelledby='model-breakdown-heading'] tbody tr", count: 1 do
        assert_select "td a[href=?]", usage_path(**dates, catalog_model_ref: "dev/text", anchor: "recent-model-usage-heading")
        assert_select "td:nth-child(2)", text: "2"
        assert_select "td:nth-child(3)", text: "42"
      end
      assert_select "table[aria-labelledby='recent-model-usage-heading'] tbody tr", count: 2 do
        assert_select "td:nth-child(2)", text: "dev/text", count: 2
      end
      assert_select "form[action=?]", usage_export_path do
        assert_select "input[name='from'][value='2026-09-29T00:00:00.000000Z']"
        assert_select "input[name='to'][value='2026-10-01T00:00:00.000000Z']"
      end
    end
  end

  test "invalid date ranges show a correction on the report form" do
    [
      [{ from_date: "2026-09-29" }, "Enter a valid start date and end date."],
      [{ from_date: "2026-09-31", to_date: "2026-10-01" }, "Enter a valid start date and end date."],
      [{ from_date: "2026-09-30", to_date: "2026-09-29" }, "The end date must be on or after the start date."],
      [{ from_date: "2026-07-01", to_date: "2026-09-29" }, "Choose a date range of 90 days or fewer."],
    ].each do |dates, message|
      get usage_path, params: dates

      assert_response :unprocessable_content
      assert_select "form[action=?] #report-date-error[role='alert']", usage_path, text: message
      assert_select "details[open] form[action=?]", usage_path
      assert_select "nav[aria-label='Date range presets'] a", count: 3
      assert_select "#usage-heading", count: 0
    end

    get usage_path, params: { from_date: "2026-07-01", to_date: "2026-09-28" }
    assert_response :success

    get usage_path, params: { days: 365 }
    assert_response :unprocessable_content
    assert_select "#report-date-error", text: "Choose a date preset or enter a custom range."

    ["invalid", 1.day.from_now.utc.iso8601(6)].each do |cutoff|
      get usage_path, params: { days: 7, as_of: cutoff }
      assert_response :unprocessable_content
      assert_select "#report-date-error", text: "Choose a date preset or enter a custom range."
    end
  end

  test "recent usage shares the workspace, consumer, and readable conversation scope and time window" do
    other_workspace = Workspace.create!(account: accounts(:cybros), creator: users(:member), owner: users(:member), name: "Other")
    other = Conversation.create!(workspace: other_workspace, creating_user: users(:member), answering_user: users(:agent))
    hidden = Conversation.create!(workspace: workspaces(:shared), creating_user: users(:owner),
      answering_user: users(:agent), access_default: "none", title: "Hidden conversation")
    travel_to Time.utc(2026, 10, 12) do
      invocation = SecureRandom.uuid_v7
      record_attempt(recorded_at: 7.days.ago, model_invocation_public_id: invocation, status: "failed")
      record_attempt(recorded_at: 1.hour.ago, model_invocation_public_id: invocation, attempt_ordinal: 2,
        total_tokens: 0, cost_amount: 0, cost_unit: "USD")
      record_attempt(recorded_at: 7.days.ago - 1.second)
      record_attempt(recorded_at: Time.current)
      record_attempt(recorded_at: 1.hour.ago, conversation: other)
      record_attempt(recorded_at: 1.hour.ago, conversation: hidden, catalog_model_ref: "dev/hidden")
      record_attempt(recorded_at: 1.hour.ago, conversation: nil)
      record_attempt(recorded_at: 1.hour.ago, consumer: users(:member))

      scope = { workspace_public_id: workspaces(:shared).public_id, agent_public_id: users(:agent).public_id, return_to: root_path }
      report_scope = scope.merge(as_of: Time.current.utc.iso8601(6))
      get usage_path, params: scope

      assert_response :success
      assert_select "section[aria-labelledby='usage-heading'] dl dt", text: "Model requests" do |labels|
        assert_equal "2", labels.sole.next_element.text
      end
      assert_select "table[aria-labelledby='model-breakdown-heading'] tbody tr", count: 1 do
        assert_select "td:nth-child(2)", text: "2"
        assert_select "td:nth-child(3)", text: "0"
      end
      assert_select "table[aria-labelledby='recent-model-usage-heading'] tbody tr", count: 2 do |rows|
        assert_equal ["Succeeded", "Failed"], rows.map { |row| row.css("td:nth-child(4)").text.strip }
        assert_equal ["0", "Not available"], rows.map { |row| row.css("td:nth-child(5)").text.strip }
        assert_equal ["0.0 USD", "Not available"], rows.map { |row| row.css("td:nth-child(6)").text.strip }
        assert_select "a[href=?]", conversation_path(@conversation, return_to: usage_path(**report_scope)), text: "Model comparison", count: 2
      end

      get usage_path, params: scope.merge(catalog_model_ref: "dev/hidden")
      assert_response :success
      assert_select "table[aria-labelledby='recent-model-usage-heading']", count: 0
      assert_select "p", text: "No attempts for this model in this date range."
      assert_select "a[href=?]", usage_path(**report_scope, anchor: "recent-model-usage-heading"), text: "Clear model filter"
    end
  end

  test "recent usage keeps the rolling window and receipt order while paging" do
    cutoff = Time.utc(2026, 10, 12, 0, 0, 0, 123456)
    travel_to cutoff, with_usec: true do
      timestamp = 1.hour.ago
      19.times { |index| record_attempt(recorded_at: timestamp + index.seconds + 1.second) }
      lower_id, higher_id = Array.new(2) { SecureRandom.uuid_v7 }.sort
      record_attempt(recorded_at: timestamp, public_id: higher_id, catalog_model_ref: "dev/newer")
      record_attempt(recorded_at: timestamp, public_id: lower_id, catalog_model_ref: "dev/older")
      record_attempt(recorded_at: timestamp - 1.second, catalog_model_ref: "dev/oldest")

      get usage_path

      assert_response :success
      assert_select "section[aria-labelledby='usage-heading'] dl dt", text: "Model requests" do |labels|
        assert_equal "22", labels.sole.next_element.text
      end
      assert_select "table[aria-labelledby='recent-model-usage-heading'] tbody tr", count: 20 do |rows|
        assert_equal "dev/newer", rows.last.css("td:nth-child(2)").text.strip
      end
      next_page = URI.parse(css_select("nav[aria-label='Recent model usage'] a[rel='next']").sole["href"])
      period = css_select("#usage-period").sole.text
      assert_equal "recent-model-usage-heading", next_page.fragment
      assert_equal "2", Rack::Utils.parse_query(next_page.query).fetch("attempts_page")

      travel 1.hour
      record_attempt(recorded_at: 1.minute.ago, catalog_model_ref: "dev/latest")
      get next_page.to_s
      assert_response :success
      assert_select "table[aria-labelledby='recent-model-usage-heading'] tbody tr", count: 2 do |rows|
        assert_equal %w[dev/older dev/oldest], rows.map { |row| row.at_css("td:nth-child(2)").text.strip }
      end
      assert_select "form[action=?] input[name='to'][value=?]", usage_export_path, cutoff.iso8601(6)
      assert_select "#usage-period", text: period

      get css_select("nav[aria-label='Date range presets'] a[aria-current='true']").sole["href"]
      assert_response :success
      assert_select "table[aria-labelledby='recent-model-usage-heading'] tbody tr:first-child td:nth-child(2)", text: "dev/latest"

      get usage_path, params: { catalog_model_ref: "dev/oldest" }
      assert_response :success
      assert_select "table[aria-labelledby='recent-model-usage-heading'] tbody tr", count: 1 do
        assert_select "td:nth-child(2)", text: "dev/oldest"
      end
      assert_select "nav[aria-label='Recent model usage']", count: 0
    end
  end

  test "recent attempts show all receipt statuses in Chinese" do
    %w[succeeded failed discarded abandoned].each_with_index do |status, index|
      record_attempt(recorded_at: 1.hour.ago - index.minutes, status:)
    end

    get usage_path, headers: { "Accept-Language" => "zh-CN" }

    assert_response :success
    assert_select "table[aria-labelledby='recent-model-usage-heading'] tbody tr td:nth-child(4)" do |cells|
      assert_equal %w[成功 已失败 已丢弃 已放弃], cells.map { |cell| cell.text.strip }
    end
  end

  test "attempt pages preserve the model, workspace, agent and model breakdown page" do
    travel_to Time.utc(2026, 10, 12) do
      21.times do |index|
        record_attempt(recorded_at: 2.hours.ago + index.seconds, total_tokens: index)
      end
      10.times do |index|
        record_attempt(recorded_at: 1.hour.ago, catalog_model_ref: "dev/model-#{index}")
      end
      anchor = "recent-model-usage-heading"
      scope = { workspace_public_id: workspaces(:shared).public_id, agent_public_id: users(:agent).public_id,
        catalog_model_ref: "dev/text", from_date: "2026-10-11", to_date: "2026-10-11", page: 2, return_to: root_path }

      get usage_path, params: scope
      assert_response :success
      assert_select "p", text: "Showing 1–20 of 21 attempts"
      assert_select "nav[aria-label='Recent model usage'] a[rel='next']" do |links|
        url = URI.parse(links.sole["href"])
        assert_equal scope.merge(attempts_page: 2).stringify_keys.transform_values(&:to_s), Rack::Utils.parse_query(url.query)
        assert_equal anchor, url.fragment
      end

      get usage_path, params: scope.merge(attempts_page: 2)
      assert_response :success
      assert_select "table[aria-labelledby='model-breakdown-heading'] tbody tr", count: 1, text: /dev\/model-9/
      assert_select "table[aria-labelledby='recent-model-usage-heading'] tbody tr", count: 1 do
        assert_select "td:nth-child(2)", text: "dev/text"
        assert_select "td:nth-child(5)", text: "0"
        destination = usage_path(**scope, attempts_page: 2, anchor:)
        assert_select "a[href=?]", conversation_path(@conversation, return_to: destination)
      end
      assert_select "a[href=?]", usage_path(**scope.except(:catalog_model_ref), anchor:), text: "Clear model filter"
      assert_select "nav[aria-label='Date range presets'] a[href=?]",
        usage_path(**scope.except(:from_date, :to_date, :page)), text: "7 days"

      get usage_path, params: scope.merge(attempts_page: 3)
      assert_response :success
      assert_select "p", text: "No attempts on this page."
      assert_select "nav[aria-label='Recent model usage'] a[rel='prev']", count: 1
    end
  end

  test "the model breakdown ranks catalog models and qualifies partial and unavailable cost" do
    accounts(:cybros).update!(cost_unit: "USD")
    travel_to Time.utc(2026, 10, 12) do
      record_attempt(recorded_at: 1.hour.ago, catalog_model_ref: "dev/partial", total_tokens: 1_200,
        cost_amount: "0.012345678", cost_unit: "USD")
      record_attempt(recorded_at: 2.hours.ago, catalog_model_ref: "dev/partial", total_tokens: 34)
      record_attempt(recorded_at: 1.hour.ago, catalog_model_ref: "dev/zero", total_tokens: 0, cost_amount: 0, cost_unit: "USD")
      record_attempt(recorded_at: 1.hour.ago, catalog_model_ref: "dev/unknown", total_tokens: 7)

      get usage_path

      assert_response :success
      assert_select "table[aria-labelledby='model-breakdown-heading'] tbody tr", count: 3 do |rows|
        assert_equal %w[dev/partial dev/unknown dev/zero], rows.map { |row| row.at_css("td a").text.strip }
        assert_equal ["2", "1", "1"], rows.map { |row| row.at_css("td:nth-child(2)").text.strip }
        assert_equal ["1,234", "7", "0"], rows.map { |row| row.at_css("td:nth-child(3)").text.strip }
        assert_equal ["0.012345678 USD Known portion only", "Not available", "0.0 USD"],
          rows.map { |row| row.at_css("td:nth-child(4)").text.squish }
      end
    end
  end

  test "the model breakdown links to remaining models without narrowing the summary" do
    travel_to Time.utc(2026, 10, 12) do
      11.times do |index|
        record_attempt(recorded_at: 1.hour.ago, catalog_model_ref: format("dev/model-%02d", index))
      end
      scope = { workspace_public_id: workspaces(:shared).public_id, agent_public_id: users(:agent).public_id }
      get usage_path, params: scope
      report_scope = scope.merge(as_of: Time.current.utc.iso8601(6))
      assert_response :success
      assert_select "table[aria-labelledby='model-breakdown-heading'] tbody tr", count: 10
      assert_select "nav[aria-label='Usage by model'] a[rel='next']" do |links|
        assert_equal report_scope.stringify_keys.merge("page" => "2"), Rack::Utils.parse_query(URI.parse(links.sole["href"]).query)
      end

      get usage_path, params: report_scope.merge(page: 2)
      assert_response :success
      assert_select "table[aria-labelledby='model-breakdown-heading'] tbody tr", count: 1, text: /dev\/model-10/
      assert_select "section[aria-labelledby='usage-heading'] dl dt", text: "Model requests" do |labels|
        assert_equal "11", labels.sole.next_element.text
      end
      assert_select "table[aria-labelledby='recent-model-usage-heading'] tbody tr", count: 11

      filter_scope = report_scope.merge(page: 2, catalog_model_ref: "dev/model-10")
      assert_select "a[href=?]", usage_path(**filter_scope, anchor: "recent-model-usage-heading"), text: "dev/model-10"
      get usage_path, params: filter_scope
      assert_response :success
      assert_select "tr[class*='bg-zinc-950/5'] a[aria-current='true']", text: "dev/model-10"
      assert_select "table[aria-labelledby='recent-model-usage-heading'] tbody tr", count: 1
      assert_select "a[href=?]", usage_path(**report_scope, page: 2, anchor: "recent-model-usage-heading"), text: "Clear model filter"
      assert_select "form[action=?] input[name='catalog_model_ref'][value='dev/model-10']", usage_export_path, count: 0
      assert_select "nav[aria-label='Usage by model'] a[rel='prev']" do |links|
        assert_equal filter_scope.stringify_keys.except("page").transform_values(&:to_s),
          Rack::Utils.parse_query(URI.parse(links.sole["href"]).query).except("page")
      end
    end
  end

  test "exports preserve exact bounds and refuse wide windows or malformed selectors" do
    get usage_export_path, params: @window.merge(to: "2027-01-15T12:15:30Z")
    assert_response :bad_request
    get usage_path, params: { workspace_public_id: workspaces(:personal).public_id }
    assert_response :not_found
    { group_by: ["status"], rank_by: { value: "cost_amount" }, limit: ["0"] }.each do |field, value|
      get usage_export_path, params: @window.merge(field => value)
      assert_response :bad_request
    end
  end

  private

    def record_attempt(recorded_at:, conversation: @conversation, consumer: users(:agent), **attributes)
      UsageRecord.create!(account: accounts(:cybros), idempotency_key: SecureRandom.uuid_v7,
        model_invocation_public_id: SecureRandom.uuid_v7, attempt_ordinal: 1,
        conversation_public_id: conversation&.public_id, consumer_user_public_id: consumer.public_id,
        provider_id: "dev", catalog_model_ref: "dev/text", wire_model_id: "text", workload: "text_generation",
        purpose: "task", service_class: "interactive", admission_shape: "priced", status: "succeeded", recorded_at:,
        **attributes)
    end
end
