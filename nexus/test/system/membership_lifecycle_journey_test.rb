require "application_system_test_case"

class MembershipLifecycleJourneyTest < ApplicationSystemTestCase
  setup do
    @owner = users(:owner)
    @member = users(:member)
  end

  test "an administrator confirms and completes removed Agent erasure" do
    agent = users(:agent)
    agent.remove
    sign_in_directly(@owner)
    visit admin_agents_url

    confirm_through_dialog { click_button "Erase removed Agents" }

    assert_text I18n.t("admin.agents.erasures.created", count: 1, pending: 0)
    assert_no_selector "[data-agent-id='#{agent.public_id}']"
    assert_predicate agent.reload, :erased?
  end

  test "a removed Agent is reassigned while its old credentials remain unusable" do
    connected = connect_agent_session(
      steward: @owner,
      agent_identifier: "removed-handoff",
      display_name: "Removed handoff",
      device_name: "Old device"
    )
    agent = connected.access_token.user
    address = connected.executor_access_token.executor

    sign_in_directly(@owner)
    visit admin_agents_url
    within("[data-agent-id='#{agent.public_id}']") { click_link @owner.display_name, href: admin_user_path(@owner) }
    assert_current_path admin_user_path(@owner)
    page.go_back
    within("[data-agent-id='#{agent.public_id}']") { find_link(agent.display_name, exact: true).send_keys(:enter) }
    assert_current_path admin_agent_path(agent)

    confirm_through_dialog { click_button "Remove Agent" }
    assert_text I18n.t("admin.agents.removed")
    assert_not_predicate connected.access_token.reload, :usable?
    assert_not_predicate connected.executor_access_token.reload, :usable?
    click_link "Change manager"

    fill_in "Search users", with: @member.email
    click_button "Search"
    assert_text "Showing 1–1 of 1 eligible user"
    within("[data-steward-candidate-id='#{@member.public_id}']") { click_button "Assign" }

    assert_text "Manager updated"
    assert_predicate agent.reload, :removed?
    assert_equal @member, agent.steward
    assert_predicate address.reload, :active?
  end
end


class MobileAgentErasureJourneyTest < MobileSystemTestCase
  test "removed Agent erasure stays usable on a narrow viewport" do
    agent = users(:agent)
    agent.remove
    sign_in_directly(users(:owner))
    visit admin_agents_url

    assert_button "Erase removed Agents"
    within("li[data-agent-id='#{agent.public_id}']") do
      assert_link agent.display_name, href: admin_agent_path(agent)
      assert_link agent.steward.display_name, href: admin_user_path(agent.steward)
      assert_text "Removed"
    end
    viewport_width = page.evaluate_script("document.documentElement.clientWidth")
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, viewport_width + 1
    confirm_through_dialog { click_button "Erase removed Agents" }
    assert_text I18n.t("admin.agents.erasures.created", count: 1, pending: 0)
  end
end
