require "application_system_test_case"
require "net/http"
require "zlib"

class UsageReportJourneyTest < ApplicationSystemTestCase
  test "a Human switches between rolling presets and custom dates on desktop and mobile" do
    human = users(:member)
    conversation = Conversation.create!(workspace: workspaces(:shared), creating_user: human, answering_user: users(:agent),
      title: "Earlier conversation")
    date = 14.days.ago.utc.to_date
    UsageRecord.create!(account: accounts(:cybros), idempotency_key: SecureRandom.uuid_v7,
      model_invocation_public_id: SecureRandom.uuid_v7, attempt_ordinal: 1,
      conversation_public_id: conversation.public_id, consumer_user_public_id: human.public_id,
      provider_id: "browser-provider", catalog_model_ref: "browser-provider/text", workload: "text_generation",
      purpose: "task", service_class: "interactive", admission_shape: "priced", status: "succeeded",
      recorded_at: date.in_time_zone("UTC") + 12.hours, total_tokens: 12)

    sign_in_directly(human)
    visit usage_path(workspace_public_id: workspaces(:shared).public_id)
    assert_selector "#usage-period", text: "Last 7 days"
    assert_no_link "Earlier conversation"
    within("nav[aria-label='Date range presets']") { click_link "30 days", exact: true }
    assert_selector "#usage-period", text: "Last 30 days"
    assert_link "Earlier conversation"
    find("summary", text: "Custom range").click
    fill_in "Start date", with: date
    fill_in "End date", with: date
    click_button "Apply date range"
    assert_selector "#usage-period", text: "(UTC)"
    assert_selector "section[aria-labelledby='usage-heading'] dl > div", text: /\AModel requests\s+1\z/
    assert_link "Earlier conversation"
    assert_field "Start date", with: date.iso8601
    assert_field "End date", with: date.iso8601

    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, mobile: true, deviceScaleFactor: 1)
    assert_equal 390, page.evaluate_script("window.innerWidth")
    viewport = page.evaluate_script("document.documentElement.clientWidth")
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, viewport + 1
    within("nav[aria-label='Date range presets']") { click_link "90 days", exact: true }
    assert_selector "#usage-period", text: "Last 90 days"
    assert_selector "nav[aria-label='Date range presets'] a[aria-current='true']", text: "90 days"
    within("section[aria-labelledby='usage-heading']") do
      metric_bottoms = all(".stat-value", minimum: 2).first(2).map do |value|
        value.evaluate_script("this.getBoundingClientRect().bottom")
      end
      assert_operator metric_bottoms.max, :<=, page.evaluate_script("window.innerHeight")
    end
    assert_no_field "Start date"
    find("summary", text: "Custom range").click
    assert_field "Start date", with: ""
    assert_link "Earlier conversation"
    within("nav[aria-label='Date range presets']") { click_link "7 days", exact: true }
    assert_selector "#usage-period", text: "Last 7 days"
    assert_no_link "Earlier conversation"
    assert_no_field "Start date"
    find("summary", text: "Custom range").click
    assert_field "Start date", with: ""
  end

  test "a Human reads a fixed summary and downloads the selected receipt evidence" do
    human = users(:member)
    conversation = Conversation.create!(workspace: workspaces(:shared), creating_user: human, answering_user: users(:agent),
      title: "Model comparison")
    %w[browser-provider alternate-provider].each do |provider|
      UsageRecord.create!(account: accounts(:cybros), idempotency_key: SecureRandom.uuid_v7,
        model_invocation_public_id: SecureRandom.uuid_v7, attempt_ordinal: 1,
        conversation_public_id: conversation.public_id, consumer_user_public_id: human.public_id,
        provider_id: provider, catalog_model_ref: "#{provider}/text", wire_model_id: "text", workload: "text_generation",
        purpose: "task", service_class: "interactive", admission_shape: "priced", status: "succeeded",
        recorded_at: 1.hour.ago, total_tokens: 12, duration_ms: 0)
    end
    sign_in_directly(human)
    scoped_usage = usage_path(workspace_public_id: workspaces(:shared).public_id)
    visit scoped_usage
    assert_text "Work usage"
    assert_text "Not available"
    assert_selector "section[aria-labelledby='usage-heading'] dl > div", text: /\AModel requests\s+2\z/
    within("table[aria-labelledby='model-breakdown-heading']") do
      assert_selector "th", text: "Recorded cost"
      click_link "browser-provider/text"
    end
    assert_text "Filtered by browser-provider/text"
    within("table[aria-labelledby='recent-model-usage-heading']") do
      assert_selector "th", text: "Recorded at"
      assert_selector "td", text: "browser-provider/text", exact_text: true
      assert_no_text "alternate-provider/text"
      click_link "Model comparison"
    end
    assert_selector "h1", text: "Model comparison"
    within("nav[aria-label='Back']") { click_link "Back" }
    assert_text "Filtered by browser-provider/text"
    find("summary", text: "Export usage").click
    within("form[action='#{usage_export_path}']") do
      find("label", exact_text: "Model").click
      assert_selector "input[name='catalog_model_ref']:focus"
    end
    click_link "Clear model filter"
    assert_no_link "Clear model filter"
    within("table[aria-labelledby='recent-model-usage-heading']") do
      assert_text "alternate-provider/text"
      assert_text "browser-provider/text"
    end
    find("summary", text: "Export usage").click
    assert_predicate find_field("From (UTC)").value, :present?
    assert_predicate find_field("To (UTC)").value, :present?
    fill_in "Provider", with: "browser-provider"
    select "Recorded cost", from: "Sort by"
    assert_selector "section[aria-labelledby='usage-heading'] dl > div", text: /\AModel requests\s+2\z/
    form = find("form[action='#{usage_export_path}']")
    fields = form.all("input[name], select[name]", visible: :all).to_h { |field| [field[:name], field.value] }
    uri = URI.join(page.current_url, "#{form[:action]}?#{URI.encode_www_form(fields)}")
    request = Net::HTTP::Get.new(uri)
    request["Cookie"] = page.driver.browser.manage.all_cookies.map { |cookie| "#{cookie.fetch(:name)}=#{cookie.fetch(:value)}" }.join("; ")
    response = Net::HTTP.start(uri.host, uri.port, open_timeout: 5, read_timeout: 10) { |http| http.request(request) }
    assert_equal "200", response.code
    records = Zlib::GzipReader.wrap(StringIO.new(response.body), &:read).lines.map { |line| JSON.parse(line) }
    assert_equal "end", records.last.fetch("type")
    assert_equal "browser-provider", records.first.dig("filters", "provider_id")
    assert_equal conversation.public_id, records.find { |record| record["type"] == "usage" }.dig("usage", "conversation_public_id")
    page.save_screenshot(Rails.root.join("tmp/screenshots/usage-report-desktop.png"))

    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, mobile: true, deviceScaleFactor: 1)
    assert_equal 390, page.evaluate_script("window.innerWidth")
    within("table[aria-labelledby='model-breakdown-heading']") do
      assert_no_selector "th", text: "Recorded cost"
      assert_selector "dl > div", text: /\AModel requests\s+1\z/
      assert_selector "dl > div", text: /\ATokens\s+12\z/
      assert_selector "dl > div", text: /\ARecorded cost\s+Not available\z/
      click_link "alternate-provider/text"
    end
    assert_text "Filtered by alternate-provider/text"
    within("table[aria-labelledby='recent-model-usage-heading']") do
      assert_no_selector "th", text: "Recorded at"
      assert_text "alternate-provider/text"
      assert_no_text "browser-provider/text"
      assert_text "Succeeded"
      assert_selector "dl > div", text: /\ATokens\s+12\z/
      assert_selector "dl > div", text: /\ARecorded cost\s+Not available\z/
    end
    click_link "Clear model filter"
    within("table[aria-labelledby='recent-model-usage-heading']") { assert_text "browser-provider/text" }
    viewport = page.evaluate_script("document.documentElement.clientWidth")
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, viewport + 1
    page.save_screenshot(Rails.root.join("tmp/screenshots/usage-report-mobile-with-attempts.png"))
  end

  test "a Human browses older attempts with a model filter on desktop and mobile" do
    human = users(:member)
    conversation = Conversation.create!(workspace: workspaces(:shared), creating_user: human, answering_user: users(:agent),
      title: "Filtered conversation")
    22.times do |index|
      provider = index.zero? ? "alternate-provider" : "browser-provider"
      UsageRecord.create!(account: accounts(:cybros), idempotency_key: SecureRandom.uuid_v7,
        model_invocation_public_id: SecureRandom.uuid_v7, attempt_ordinal: 1,
        conversation_public_id: conversation.public_id, consumer_user_public_id: human.public_id,
        provider_id: provider, catalog_model_ref: "#{provider}/text", workload: "text_generation",
        purpose: "task", service_class: "interactive", admission_shape: "priced", status: "succeeded",
        recorded_at: 1.hour.ago + index.seconds, total_tokens: index)
    end
    sign_in_directly(human)
    visit usage_path(workspace_public_id: workspaces(:shared).public_id)
    within("nav[aria-label='Date range presets']") { click_link "30 days", exact: true }
    assert_selector "#usage-period", text: "Last 30 days"
    within("table[aria-labelledby='model-breakdown-heading']") { click_link "browser-provider/text" }
    assert_text "Filtered by browser-provider/text"
    within("nav[aria-label='Recent model usage']") { click_link "Next" }
    assert_selector "#usage-period", text: "Last 30 days"
    within("table[aria-labelledby='recent-model-usage-heading']") do
      assert_selector "tbody tr", count: 1
      assert_text "browser-provider/text"
      click_link "Filtered conversation"
    end
    assert_selector "h1", text: "Filtered conversation"
    within("nav[aria-label='Back']") { click_link "Back" }
    assert_text "Filtered by browser-provider/text"
    assert_selector "#usage-period", text: "Last 30 days"
    assert_selector "table[aria-labelledby='recent-model-usage-heading'] tbody tr", count: 1

    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, mobile: true, deviceScaleFactor: 1)
    assert_equal 390, page.evaluate_script("window.innerWidth")
    within("nav[aria-label='Recent model usage']") { click_link "Previous" }
    assert_selector "table[aria-labelledby='recent-model-usage-heading'] tbody tr", count: 20
    within("nav[aria-label='Recent model usage']") { click_link "Next" }
    assert_selector "table[aria-labelledby='recent-model-usage-heading'] tbody tr", count: 1
    assert_text "Filtered by browser-provider/text"
    click_link "Clear model filter"
    assert_no_text "Filtered by browser-provider/text"
    assert_selector "table[aria-labelledby='recent-model-usage-heading'] tbody tr", count: 20
  end
end

class MobileUsageReportJourneyTest < MobileSystemTestCase
  test "the date selector and file options fit a narrow viewport" do
    sign_in_directly(users(:member))
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, mobile: true, deviceScaleFactor: 1)
    visit usage_path
    assert_text "Work usage"
    assert_equal 390, page.evaluate_script("window.innerWidth")
    assert_equal 0, page.evaluate_script("window.scrollY")
    assert_text "Last 7 days"
    within("section[aria-labelledby='usage-heading']") do
      viewport_height = page.evaluate_script("window.innerHeight")
      ["Model requests", "Tokens"].each do |label|
        value = find("dl > div", text: /\A#{label}\s+0\z/).find("dd")
        top, bottom = value.evaluate_script("[this.getBoundingClientRect().top, this.getBoundingClientRect().bottom]")
        assert_operator top, :>=, 0, label
        assert_operator bottom, :<=, viewport_height, label
      end
    end
    assert_text "No model attempts recorded in this date range."
    find("summary", text: "Export usage").click
    within_fieldset "File options" do
      select "Model", from: "Group by"
      fill_in "Top groups (1–50)", with: "5"
    end
    within("details[aria-label='Export usage']") do
      assert_button "Download report"
      assert_no_button "Apply"
    end
    assert_no_selector "table"
    viewport = page.evaluate_script("document.documentElement.clientWidth")
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, viewport + 1
    page.save_screenshot(Rails.root.join("tmp/screenshots/usage-report-mobile.png"))
  end
end
