require "application_system_test_case"
require_relative "../test_helpers/runs_result_delivery_test_helper"

class ConsoleNavigationTest < MobileSystemTestCase
  include ActiveJob::TestHelper
  include RunsResultDeliveryTestHelper

  test "the Run views menu exposes every destination on a phone" do
    _turn, run = open_turn!("Review the changes")
    origin = workspace_runs_path(@workspace, kind: "all")
    sign_in_directly(@human)
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
      width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    visit run_path(run, return_to: origin)
    assert_equal 390, page.evaluate_script("document.documentElement.clientWidth")

    within "nav[aria-label='Run views']" do
      summary = find("summary", exact_text: "Overview")
      assert_no_link "Text corrections"
      summary.send_keys(:enter)
      assert_selector "a[aria-current=page]", exact_text: "Overview"
      assert_link "Conversation"
      find_link("Text corrections").send_keys(:escape)
      assert_no_link "Text corrections"
      assert_focused "nav[aria-label='Run views'] summary", "closing the menu should restore focus to its trigger"
      summary.send_keys(:enter)
      page.save_screenshot(Rails.root.join("tmp/screenshots/run-views-mobile.png"))
      click_link "Text corrections", exact: true
    end

    assert_current_path run_steers_path(run, return_to: origin)
    within "nav[aria-label='Run views']" do
      find("summary", exact_text: "Text corrections").click
      assert_selector "a[aria-current='page']", text: "Text corrections"
    end
    page.go_back
    assert_current_path run_path(run, return_to: origin)
    assert_selector "nav[aria-label='Run views'] summary", exact_text: "Overview"
    click_link "Back to work", href: origin
    assert_current_path origin
  end
end
