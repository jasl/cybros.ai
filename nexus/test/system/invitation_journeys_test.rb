require "application_system_test_case"

class InvitationAdministrationTest < ApplicationSystemTestCase
  test "invitation row focus order follows its controls" do
    invitation = accounts(:cybros).invitations.create!(
      inviter: users(:owner),
      email: "focus-order@example.com",
      last_delivery_requested_at: Invitation::RESEND_INTERVAL.ago - 1.second
    )
    sign_in_directly(users(:owner))

    visit admin_invitations_url

    within("[data-invitation-id='#{invitation.public_id}']") do
      summary = find("summary", text: "Invitation actions")
      assert_no_button "Copy"
      summary.send_keys(:enter)
      assert_selector "details[open]"
      summary.send_keys(:tab)
      assert_selector "input[name=acceptance_link]:focus"
      find("input:focus").send_keys(:tab)
      assert_selector "button:focus", text: "Copy"
      find("button:focus").send_keys(:tab)
      assert_selector "button:focus", text: "Resend"
      find("button:focus").send_keys(:tab)
      assert_selector "button:focus", text: "Revoke"
      summary.click
      assert_selector "summary:focus"
      assert_no_button "Copy"
    end
  end
end

class MobileInvitationAdministrationTest < MobileSystemTestCase
  test "invitation administration stays usable at phone width" do
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
      width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    pending_email = "#{"a" * 64}@#{"b" * 63}.#{"c" * 63}.#{"d" * 57}.com"
    pending_invitation = accounts(:cybros).invitations.create!(inviter: users(:owner), email: pending_email)
    accounts(:cybros).invitations.create!(
      inviter: users(:owner), email: "expired@example.com", expires_at: 1.day.ago
    )
    sign_in_directly(users(:owner))

    visit admin_invitations_url
    assert_field "Email"
    assert_text pending_email
    assert_no_text "expired@example.com"

    within("[data-invitation-id='#{pending_invitation.public_id}']") do
      assert_no_button "Revoke"
      find("summary", text: "Invitation actions").click
      assert_button "Revoke"
      assert_field "Invitation link for #{pending_email}", readonly: true
      copy = find_button("Copy")
      assert copy.evaluate_script("this.getBoundingClientRect().right <= document.documentElement.clientWidth")
    end

    within("nav[aria-label='Invitation filters']") do
      assert_link "Pending"
      click_link "All"
    end
    within("li[data-invitation-id]", text: "expired@example.com") do
      assert_text "Expired"
      find("summary", text: "Invitation actions").click
      assert_no_button "Copy"
      assert_button "Expired", disabled: true
      assert_button "Revoke"
    end

    document_width = page.evaluate_script("document.documentElement.scrollWidth")
    viewport_width = page.evaluate_script("document.documentElement.clientWidth")
    assert_operator document_width, :<=, viewport_width
  end
end

class MobileInvitationAcceptanceTest < MobileSystemTestCase
  test "long invitation identity text stays within the phone viewport" do
    account = accounts(:cybros)
    account.update!(name: "N" * Account::NAME_MAX_LENGTH)
    email = "#{"a" * 64}@#{"b" * 63}.#{"c" * 63}.#{"d" * 57}.com"
    invitation = account.invitations.create!(inviter: users(:owner), email: email)

    visit join_url(token: invitation.acceptance_token)

    document_width = page.evaluate_script("document.documentElement.scrollWidth")
    viewport_width = page.evaluate_script("document.documentElement.clientWidth")
    assert_operator document_width, :<=, viewport_width
  end
end

class InvitationAcceptanceTest < ApplicationSystemTestCase
  test "invitation submits and restores the application document policy" do
    invitation = accounts(:cybros).invitations.create!(inviter: users(:owner), email: "invited@example.test")
    visit join_url(token: invitation.acceptance_token)
    assert_selector "meta[name=referrer][content=no-referrer]", visible: :all
    fill_in "Your name", with: "Invited Member"
    fill_in "Password", with: "InvitationPassword123!", exact: true
    fill_in "Repeat password", with: "InvitationPassword123!"
    click_button "Accept invitation"
    assert_selector "main h1", text: "Overview"
    assert_selector "meta[name=referrer][content=same-origin]", visible: :all
    assert_selector "meta[name=referrer]", count: 1, visible: :all
  end
end
