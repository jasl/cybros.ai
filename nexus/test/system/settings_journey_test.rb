require "application_system_test_case"

class SettingsJourneyTest < ApplicationSystemTestCase
  test "settings navigate within one frame and render write errors as a full page" do
    member = users(:member)
    sign_in_directly(member)

    visit root_url
    visit settings_url
    assert_title "Settings · Nexus"

    within "turbo-frame#settings" do
      assert_field "Display name", with: member.display_name
      choose_settings_section "Email"
      assert_current_path settings_email_path
      assert_title "Settings · Nexus"
      fill_in "Email", with: "new@example.com"
      fill_in "Current password", with: "wrong"
      click_button "Change email"
    end

    assert_text "Current password is invalid"
    assert_field "Email", with: "new@example.com"
    assert_no_field "Display name"

    within "turbo-frame#settings" do
      choose_settings_section "Profile"
      assert_current_path settings_path
      assert_field "Display name", with: member.display_name
      assert_no_text "Current password is invalid"
    end
    page.go_back
    assert_current_path root_path
    assert_equal member.identity.email, member.identity.reload.email
  end

  test "a settings write refreshes the outer account shell" do
    member = users(:member)
    sign_in_directly(member)
    visit root_url
    within("aside") { click_link "Settings" }
    assert_text "Choose how your name appears in Nexus."

    fill_in "Display name", with: "Renamed Member"
    click_button "Save"

    assert_text "Profile updated."
    open_user_menu
    within ".account-menu[open]" do
      assert_selector "p", text: "Renamed Member", exact_text: true
      assert_no_selector "p", text: member.display_name, exact_text: true
    end

    close_user_menu_by_outside_click
    within "turbo-frame#settings" do
      choose_settings_section "Email"
    end
    assert_no_text "Profile updated."
  end

  test "narrow settings menu opens by keyboard and fits inside the page" do
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
      width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    sign_in_directly(users(:member))
    visit settings_url

    navigation = find("nav[aria-label='Settings']")
    trigger = navigation.find("summary", text: "Settings sections", exact_text: true)
    trigger.send_keys(:enter)
    assert_selector "nav details[open]"
    assert_selector "nav[aria-label='Settings'] a[aria-current='page']", text: "Profile", exact_text: true
    navigation.find_link("MCP connections").send_keys(:escape)
    assert_no_selector "nav details[open]"
    assert_focused "nav summary", "Escape should return focus to the settings section control"
    assert_equal 390, page.evaluate_script("document.documentElement.scrollWidth")
    trigger.send_keys(:enter)
    navigation.find_link("MCP connections").send_keys(:enter)
    assert_current_path settings_mcp_connections_path
    within "turbo-frame#settings" do
      assert_selector "nav summary", text: "Settings sections", exact_text: true
      assert_selector "h1", text: "MCP connections", exact_text: true, count: 1
      assert_text "Connect remote services for your agents."
      assert_no_text "Manage your profile, sign-in credentials, and active sessions."
      assert_link "New connection", href: new_settings_mcp_connection_path
    end
    assert_equal 390, page.evaluate_script("document.documentElement.scrollWidth")
    visit settings_mcp_connections_url
    assert_selector "main h1", text: "MCP connections", exact_text: true, count: 1
    assert_no_selector "header nav[aria-label='Breadcrumb']", text: "MCP connections"
  end

  test "an expired session breaks out of the settings frame to sign in" do
    member = users(:member)
    sign_in_directly(member)
    visit settings_url
    member.identity.sessions.order(:id).last.destroy!

    within "turbo-frame#settings" do
      choose_settings_section "Email"
    end

    assert_current_path new_session_path(return_to: settings_email_path)
    assert_field "Email"
    assert_no_text "Content missing"
  end

  test "the Persona controls show a keyboard focus ring at narrow width" do
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
      width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    sign_in_directly(users(:member))
    visit settings_persona_path

    find_button("Save Persona").send_keys([:shift, :tab])
    assert_focused "textarea", "Shift+Tab from Save Persona should focus the editor"
    assert_equal "solid", page.evaluate_script("getComputedStyle(document.activeElement).outlineStyle")
    assert_equal "2px", page.evaluate_script("getComputedStyle(document.activeElement).outlineWidth")
    page.send_keys([:shift, :tab])
    assert_focused "select", "Shift+Tab from the editor should focus the role selector"
    assert_equal "solid", page.evaluate_script("getComputedStyle(document.activeElement).outlineStyle")
  end
end
