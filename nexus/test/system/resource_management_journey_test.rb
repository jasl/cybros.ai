require "application_system_test_case"

module ResourceManagementJourney
  extend ActiveSupport::Concern

  included do
    test "Agent and Runner management share a usable connection and credential journey" do
      human = users(:member)
      agent = human.build_agent(display_name: "Application#{"x" * 80}").tap(&:save!)
      # A nonmatching row makes the count below wait for the filtered response.
      human.build_agent(display_name: "Another application").save!
      sign_in_directly(human)
      visit agents_url
      assert_link "Connect agent", href: agent_connection_path
      assert_agent_filter_layout
      fill_in "Search Agents", with: "@#{agent.handle}"
      select "Active", from: "Status"
      click_button "Filter"
      assert_selector "[data-agent-id]", count: 1
      find_link(agent.display_name).send_keys(:enter)
      assert_current_path agent_path(agent)
      assert_selector "h2", text: "Application connection"
      assert_selector "h2", text: "Management"
      assert_selector "h2", text: "Diagnostics"
      assert_resource_page_width
      page.save_screenshot(Rails.root.join("tmp/screenshots/agent-management-#{page.evaluate_script("document.documentElement.clientWidth")}.png"))
      visit runners_url
      click_link "Connect runner"
      assert_current_path runner_connection_path
      assert_link "I have a device code"
      assert_no_link text: /Create private Runner/
      runner = connect_runner(manager: human, display_name: "Runner#{"y" * 80}").executor_access_token.executor
      visit runners_url
      click_link runner.display_name
      assert_current_path runner_path(runner)
      assert_text "Ready"
      assert_resource_page_width
      page.save_screenshot(Rails.root.join("tmp/screenshots/runner-management-#{page.evaluate_script("document.documentElement.clientWidth")}.png"))
      click_link "View 0 related runs"
      assert_current_path runner_runs_path(runner)
      select "Running", from: "Status"
      click_button "Apply filters"
      assert_current_path(/status=running/)
      click_link "Reset"
      assert_current_path runner_runs_path(runner)
      assert_select "Status", selected: "All statuses"
      click_link runner.display_name, exact: true
      assert_current_path runner_path(runner)
      confirm_through_dialog { click_button "Revoke credentials" }
      assert_current_path runner_path(runner)
      assert_text "No credential"
      confirm_through_dialog { click_button "Remove connection" }
      assert_current_path runner_path(runner)
      assert_text "Revoked"
      assert_no_button "Remove connection"
      assert_resource_page_width
    end
  end

  private

    def assert_agent_filter_layout
      header = find("main").find("header", text: "My agents")
      search = header.find_field("Search Agents")
      status = header.find_field("Status")
      filter = header.find_button("Filter")
      connect = header.find_link("Connect agent")
      header_bounds, search_bounds, status_bounds, filter_bounds, connect_bounds =
        page.evaluate_script(<<~JAVASCRIPT, header, search, status, filter, connect)
          Array.from(arguments, (element) => {
            const { bottom, left, right, top } = element.getBoundingClientRect()
            return { bottom, left, right, top }
          })
        JAVASCRIPT

      assert_in_delta status_bounds.fetch("bottom"), filter_bounds.fetch("bottom"), 2
      if page.evaluate_script("window.innerWidth") < 600
        assert_operator search_bounds.fetch("bottom"), :<, status_bounds.fetch("top")
        assert_in_delta header_bounds.fetch("left"), search_bounds.fetch("left"), 2
        assert_in_delta header_bounds.fetch("right"), search_bounds.fetch("right"), 2
        assert_operator filter_bounds.fetch("bottom"), :<, connect_bounds.fetch("top")
      else
        assert_in_delta search_bounds.fetch("bottom"), filter_bounds.fetch("bottom"), 2
        assert_in_delta filter_bounds.fetch("bottom"), connect_bounds.fetch("bottom"), 2
      end
    end

    def assert_resource_page_width
      assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=,
        page.evaluate_script("document.documentElement.clientWidth") + 1
    end
end

class ResourceManagementJourneyTest < ApplicationSystemTestCase
  include ResourceManagementJourney
end

class NarrowResourceManagementJourneyTest < ApplicationSystemTestCase
  include ResourceManagementJourney

  setup do
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
      width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
  end

  test "the mobile directory keeps filtered pages, labeled facts, and named links reachable" do
    member = users(:member)
    names = (0..AgentsController::PAGE_SIZE).map { |index| format("Inventory application %02d", index) }
    agents = names.map { |name| member.build_agent(display_name: name).tap(&:save!) }
    sign_in_directly(member)
    visit agents_url(query: "Inventory", status: "active")
    assert_equal 390, page.evaluate_script("window.innerWidth")

    within("nav[aria-label='Agent pages']") do
      assert_no_link "2", exact: true
      click_link "Next"
    end
    row = find("li[data-agent-id='#{agents.last.public_id}']")
    within(row) do
      assert_selector "dt", text: "Registration", exact_text: true
      assert_selector "dd", text: "Not registered", exact_text: true
      assert_selector "dt", text: "Credential readiness", exact_text: true
      assert_selector "dt", text: "Presence", exact_text: true
      assert_selector "a[href='#{agent_path(agents.last)}']", count: 1
      labels = find("dl", text: "Registration")
      menu = find("summary[aria-label]")
      values = labels.all("dd", count: 3)
      value_lefts = values.map { |value| value.evaluate_script("this.getBoundingClientRect().left") }
      assert_in_delta value_lefts.min, value_lefts.max, 1
      label_right = labels.evaluate_script("this.getBoundingClientRect().right")
      menu_right = menu.evaluate_script("this.getBoundingClientRect().right")
      assert_in_delta label_right, menu_right, 1
      action = find_link(names.last, exact: true)
      assert action.evaluate_script("this.getBoundingClientRect().right <= document.documentElement.clientWidth")
    end
    within("nav[aria-label='Agent pages']") { click_link "Previous" }
    assert_field "Search Agents", with: "Inventory"
    assert_selector :select, "Status", selected: "Active"
    within("li[data-agent-id='#{agents.first.public_id}']") { find_link(names.first, exact: true).send_keys(:enter) }
    assert_current_path agent_path(agents.first)
  end
end
