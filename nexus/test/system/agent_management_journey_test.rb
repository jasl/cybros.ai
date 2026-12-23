require "application_system_test_case"

class AgentManagementJourneyTest < ApplicationSystemTestCase
  test "a steward can change a connected Agent's saved tool approval mode" do
    owner = users(:owner)
    agent = connect_agent_session(steward: owner, agent_identifier: "approval-journey",
      display_name: "Approval journey").access_token.user
    agent.update!(approval_mode: "ask", kernel_tools: ["nexus.memory.read"])
    sign_in_directly(owner)

    visit agents_url
    click_link "Approval journey", href: agent_path(agent)
    assert_current_path agent_path(agent)

    visit agents_url
    within "[data-agent-id='#{agent.public_id}']" do
      actions = find("summary[aria-label='Actions for Approval journey']")
      assert_no_link "Agent configuration"
      actions.send_keys(:enter)
      find_link("Agent configuration").send_keys(:escape)
      assert_no_link "Agent configuration"
      assert_focused "summary[aria-label='Actions for Approval journey']",
        "Escape should return focus to the Agent actions"
      actions.send_keys(:enter)
      click_link "Agent configuration", href: agent_configuration_path(agent)
    end
    assert_selector :select, "Tool approval", selected: "Ask for approval"
    select "Allow without asking", from: "Tool approval"
    click_button "Save tool approval"

    assert_text "Tool approval saved."
    page.refresh
    assert_selector :select, "Tool approval", selected: "Allow without asking"
    assert_equal "bypass", agent.reload.approval_mode
  end
end

class MobileAgentManagementJourneyTest < MobileSystemTestCase
  test "a steward can inspect registration and edit approval on a 390px screen" do
    owner = users(:owner)
    result = connect_agent_session(
      steward: owner, agent_identifier: "i" * User::AGENT_IDENTIFIER_MAX_LENGTH,
      display_name: "L" * User::DISPLAY_NAME_MAX_LENGTH,
      device_name: "D" * Executor::DISPLAY_NAME_MAX_LENGTH
    )
    sign_in_directly(owner)

    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, mobile: true, deviceScaleFactor: 1)
    visit agent_url(result.access_token.user.public_id)

    assert_button "Revoke credentials"
    viewport_width = page.evaluate_script("document.documentElement.clientWidth")
    # Long names wrap inside the registration details; the page itself never scrolls sideways,
    # and no control is pushed out of reach.
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"),
      :<=, viewport_width + 1, "the page must not scroll horizontally"
    bounds = page.evaluate_script(<<~JAVASCRIPT, find_button("Revoke credentials"))
      (() => {
        const rect = arguments[0].getBoundingClientRect()
        return { left: rect.left, right: rect.right }
      })()
    JAVASCRIPT
    assert_operator bounds.fetch("left"), :>=, 0
    assert_operator bounds.fetch("right"), :<=, viewport_width

    visit agents_url
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, viewport_width + 1
    within "[data-agent-id='#{result.access_token.user.public_id}']" do
      find("summary[aria-label^='Actions for ']").click
      click_link "Agent configuration", href: agent_configuration_path(result.access_token.user)
    end
    select "Apply approval rules", from: "Tool approval"
    click_button "Save tool approval"

    assert_text "Tool approval saved."
    page.refresh
    assert_selector :select, "Tool approval", selected: "Apply approval rules"
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, viewport_width + 1
  end
end
