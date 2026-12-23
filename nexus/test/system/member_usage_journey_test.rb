require "application_system_test_case"

class MemberUsageJourneyTest < ApplicationSystemTestCase
  test "an administrator can compare costs and distinguish a zero limit from a cleared limit" do
    account = accounts(:cybros)
    account.update!(cost_unit: "USD")
    member = users(:member)
    member.update!(display_name: "运营 · " + "International" * 3)
    UsageRecord.create!(account:, idempotency_key: SecureRandom.uuid_v7,
      model_invocation_public_id: SecureRandom.uuid_v7, attempt_ordinal: 1,
      consumer_user_public_id: member.public_id, payer_user_public_id: member.public_id,
      provider_id: "dev", catalog_model_ref: "dev/text", wire_model_id: "text",
      workload: "text_generation", purpose: "task", service_class: "interactive",
      admission_shape: "priced", status: "succeeded", recorded_at: 1.minute.ago,
      total_tokens: 123_456, cost_amount: "0.012345678")
    sign_in_directly(users(:owner))
    visit admin_model_usage_url
    row = find("tr[data-member-usage-id='#{member.public_id}']")
    amount = "0.012345678 USD"
    within(row) do
      assert_text amount
      all("span", exact_text: amount, minimum: 2).each do |value|
        assert value.evaluate_script("this.clientHeight <= parseFloat(getComputedStyle(this).lineHeight) + 1"),
          "a typical cost and unit should fit on one line"
      end
    end

    browser = page.driver.browser
    [1024, 390].each do |width|
      browser.execute_cdp("Emulation.setDeviceMetricsOverride", width:, height: 844, mobile: true, deviceScaleFactor: 1)
      assert_equal width, page.evaluate_script("window.innerWidth")
      assert_equal width, page.evaluate_script("document.documentElement.scrollWidth")
      within(row) do
        values = all("dd", count: 4)
        assert_equal 1, values.map { |value| value.rect.x }.uniq.size
        assert_text amount
      end
    end

    row.find_link(member.display_name).click
    assert_current_path admin_user_path(member)
    fill_in "Cost limit (USD)", with: "0"
    click_button "Save cost limit"
    assert_text "Limit reached"
    assert_selector "[data-quota-progress] progress[value='100']"
    assert_equal 0, member.reload.cost_limit
    click_button "Clear limit"
    assert_no_selector "[data-quota-progress]"
    assert_no_button "Clear limit"
    assert_nil member.reload.cost_limit
  end
end
