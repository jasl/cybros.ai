require "application_system_test_case"

class DeviceConnectionMappingJourneysTest < ApplicationSystemTestCase
  test "device connection survives refresh and browser back-forward history" do
    pairing = request_connection
    grant = DeviceAuthorization.find_by_device_code(pairing.fetch("device_code"))
    assert grant

    review_connection(pairing)
    assert_current_path oauth_device_grant_path(grant.public_id)
    assert_equal 1, grant.reload.exposure_count
    page.save_screenshot(Rails.root.join("tmp/screenshots/device-consent-desktop.png"))

    page.refresh
    assert_current_path oauth_device_grant_path(grant.public_id)
    assert_text pairing.fetch("user_code")
    assert_equal 1, grant.reload.exposure_count

    page.go_back
    assert_text "Connect a device"
    assert_field "Device code", with: pairing.fetch("user_code")

    page.go_forward
    assert_current_path oauth_device_grant_path(grant.public_id)
    assert_text "Connect agent program"
    assert_text pairing.fetch("user_code")
    assert_equal 1, grant.reload.exposure_count
  end

  test "device consent keeps appearance and sign-out on the verified grant" do
    pairing = request_connection
    grant = DeviceAuthorization.find_by_device_code(pairing.fetch("device_code"))
    review_connection(pairing)

    assert_link "Back to the Nexus console", href: root_path
    open_user_menu
    within(".account-menu[open]") do
      click_button "Dark"
      assert_selector "button[aria-pressed='true']", text: "Dark"
      click_button "Sign out"
    end
    assert_current_path new_session_path(return_to: oauth_device_grant_path(grant.public_id))
    assert_selector "html[data-theme='dark']"
    assert_field "Email"
  end

  test "narrow device consent shows the code before the decision and supports cancel" do
    pairing = request_connection
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
      width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    review_connection(pairing)

    code = find("section[aria-labelledby='device-comparison-heading'] p", exact_text: pairing.fetch("user_code"))
    connect = find_button("Connect", exact: true)
    assert_operator code.evaluate_script("this.getBoundingClientRect().top"), :<,
      connect.evaluate_script("this.getBoundingClientRect().top")
    assert_equal 390, page.evaluate_script("document.documentElement.scrollWidth")
    page.save_screenshot(Rails.root.join("tmp/screenshots/device-consent-mobile.png"))

    click_button "Cancel", exact: true
    assert_text "This connection was canceled."
    click_link "Back to code entry"
    assert_field "Device code"
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  private

    def request_connection
      machine_session.post oauth_device_authorization_path, params: {
        client_id: OAuth::DEVICE_CLIENT_ID,
        agent_identifier: "history-program-installation",
        agent_display_name: "History program",
        executor_display_name: "Journey app",
      }

      assert_equal 200, machine_session.response.status
      assert_equal "no-store", machine_session.response.headers["Cache-Control"]
      machine_session.response.parsed_body
    end

    def review_connection(pairing)
      sign_in_directly(users(:owner))
      visit URI(pairing.fetch("verification_uri_complete")).request_uri

      assert_field "Device code", with: pairing.fetch("user_code")
      click_button "Continue"
      assert_text "Connect agent program"
      assert_text pairing.fetch("user_code")
    end

    def machine_session
      @machine_session ||= ActionDispatch::Integration::Session.new(Rails.application)
    end
end
