require "application_system_test_case"
require_relative "../test_helpers/first_boot_model_setup_journey"

class FirstBootModelSetupTest < ApplicationSystemTestCase
  include FirstBootModelSetupJourney

  setup do
    Account.destroy_all
  end

  test "overview follows the founding owner model setup and Agent connection" do
    configure_first_provider(screenshot: "desktop")
  end

  test "the overview remains usable before model setup and Agent connection" do
    found_installation
    visit workspaces_url
    assert_selector "h1", text: "Workspaces"
    visit root_url
    assert_link "Configure model providers", href: admin_model_providers_path
    assert_link "Connect an Agent", href: agent_connection_path
    assert_no_selector "main section[aria-label='Needs attention']"
    recent = find("section[aria-labelledby='recent-work-heading']")
    usage = find("section[aria-labelledby='usage-heading']")
    resources = find("section[aria-labelledby='resources-heading']")
    stats = usage.all("dl > div", count: 3)
    assert_equal ["Model calls", "Tokens", "Recorded cost"], stats.map { |stat| stat.find("dt").text }
    stats.each_cons(2) do |left, right|
      assert_in_delta left.native.rect.y, right.native.rect.y, 1
    end
    within(usage) { assert_text "Last 7 days" }
    within(resources) do
      assert_no_text "Last 7 days"
      within find("li", text: "Agents") do
        assert_link "Agents 0", href: agents_path
        assert_link "Connect an Agent", href: agent_connection_path
      end
      within find("li", text: "Workspaces") do
        assert_link "Workspaces 0", href: workspaces_path
        assert_link "Create Workspace", href: new_workspace_path
      end
    end
    [usage, recent, resources].each_cons(2) do |above, below|
      assert_operator above.evaluate_script("this.getBoundingClientRect().bottom"), :<=,
        below.evaluate_script("this.getBoundingClientRect().top")
    end
    assert_operator recent.evaluate_script("this.getBoundingClientRect().width"), :>,
      find("main").evaluate_script("this.clientWidth * 0.9")
    assert_empty ModelProviderConfig.where(account: Account.sole)
    assert_equal "USD", Account.sole.cost_unit

    visit setup_url
    assert_current_path root_path
    assert_equal 1, Account.count
  end

  test "advanced cost units expose validation errors and preserve the chosen value" do
    found_installation(screenshot: "desktop", cost_unit: "credits")
  end
end

class MobileFirstBootModelSetupTest < MobileSystemTestCase
  include FirstBootModelSetupJourney

  setup do
    Account.destroy_all
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
      width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
  end

  test "first boot provider setup stays usable at 390 pixels" do
    configure_first_provider(screenshot: "mobile-390")
    assert_equal 390, page.evaluate_script("window.innerWidth")
  end

  test "advanced cost unit errors remain editable at 390 pixels" do
    found_installation(screenshot: "mobile-390", cost_unit: "credits")
  end
end
