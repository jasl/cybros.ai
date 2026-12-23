require "application_system_test_case"
require_relative "../test_helpers/schedules_console_test_helper"

class SchedulesConsoleJourneyTest < ApplicationSystemTestCase
  include SchedulesConsoleTestHelper

  setup do
    @human = users(:member)
    @workspace = workspaces(:shared)
    DevModelLane.ensure_enabled!(accounts(:cybros))
    @conversation = schedule_conversation(title: "Scheduled inbox")
    @job = console_schedule
  end

  test "dismissing cancellation returns keyboard focus to schedule actions" do
    sign_in_directly(@human)
    visit conversation_schedule_path(@conversation, @job)

    [:escape, :enter].each do |key|
      find("summary", text: "Schedule actions").send_keys(:enter)
      find_button("Cancel schedule").send_keys(:enter)
      find("#turbo-confirm[open] button[value='cancel']:focus").send_keys(key)
      assert_no_selector "#turbo-confirm[open]"
      assert_selector "details:not([open]) > summary:focus", text: "Schedule actions"
      assert_predicate @job.reload, :active?
    end
  end

  test "a human filters schedules, changes the clock and follows its exact waiting input" do
    sign_in_directly(@human)
    visit workspace_schedules_path(@workspace)
    previous_body = find("body", visible: :all).native
    click_button "Apply filters"
    assert_selector("body", visible: :all) { |body| body.native != previous_body }
    click_link "Inbox review", exact: true
    assert_no_text "Review the inbox"
    find("summary", text: "Saved instructions", exact_text: true).click
    assert_text "Ask the parent to respond"
    assert_text "Review the inbox"
    click_button "Pause schedule"
    assert_button "Resume schedule"
    click_button "Run now"
    assert_text "Schedule command accepted."
    assert_button "Resume schedule"
    child = @job.reload.last_execution_conversation
    assert_equal @human, child.creating_user
    assert_nil @job.next_run_at
    detail = URI.parse(page.current_url).request_uri
    click_link "View waiting input"
    assert_selector "[data-input-id='#{child.scheduled_input_public_id}']"
    within("main nav[aria-label='Back']") { click_link }
    assert_current_path detail
    click_link "Execution history"
    within("table[aria-label='Execution history'] tr[data-execution-id='#{child.public_id}']") do
      assert_link "View waiting input", href: conversation_input_path(child, child.scheduled_input_public_id, return_to: URI.parse(page.current_url).request_uri)
    end
    page.save_screenshot(Rails.root.join("tmp/screenshots/schedules-history-desktop.png"))
    within("main nav[aria-label='Back']") { click_link }
    click_button "Resume schedule"
    assert_button "Pause schedule"
    find("summary", text: "Schedule actions", exact_text: true).click
    confirm_through_dialog { click_button "Cancel schedule" }
    assert_text "Canceled"
    assert_no_button "Run now"
    assert_empty child.inputs
  end
end

class MobileSchedulesConsoleJourneyTest < MobileSystemTestCase
  include SchedulesConsoleTestHelper

  test "a narrow schedule page keeps its controls and history reachable" do
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
      width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    @human = users(:member)
    @workspace = workspaces(:shared)
    DevModelLane.ensure_enabled!(accounts(:cybros))
    @conversation = schedule_conversation
    job = console_schedule(name: "A schedule with a long readable title across a narrow viewport")
    sign_in_directly(@human)
    visit workspace_schedules_path(@workspace)
    click_link job.name
    assert_button "Pause schedule"
    within("main header", match: :first) do
      assert_text "Schedule rule"
      assert_text "Next run"
    end
    assert_viewport_contains_page
    click_button "Pause schedule"
    assert_button "Resume schedule"
    find("summary", text: "Saved instructions", exact_text: true).click
    find("summary", text: "Saved execution configuration").click
    assert_text "mock-text"
    assert_viewport_contains_page
    page.save_screenshot(Rails.root.join("tmp/screenshots/schedules-detail-mobile.png"))
    click_link "Execution history"
    assert_text "No executions are available to view."
    assert_viewport_contains_page
    within("main nav[aria-label='Back']") { click_link }
    assert_button "Resume schedule"
    click_button "Run now"
    assert_text "Schedule command accepted."
    child = job.reload.last_execution_conversation
    click_link "Execution history"
    within("table[aria-label='Execution history'] tr[data-execution-id='#{child.public_id}']") do
      assert_link "View waiting input"
    end
    assert_viewport_contains_page
    assert_equal 390, page.evaluate_script("document.documentElement.clientWidth")
    table = find("table[aria-label='Execution history']")
    assert page.evaluate_script("arguments[0].scrollWidth <= arguments[0].parentElement.clientWidth + 1", table.native)
    page.save_screenshot(Rails.root.join("tmp/screenshots/schedules-history-mobile-390.png"))
    click_link "View waiting input"
    assert_selector "[data-input-id='#{child.scheduled_input_public_id}']"
  end

  private

    def assert_viewport_contains_page
      viewport = page.evaluate_script("document.documentElement.clientWidth")
      assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, viewport + 1
    end
end
