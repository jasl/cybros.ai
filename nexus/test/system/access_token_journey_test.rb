require "application_system_test_case"

class AccessTokenJourneyTest < ApplicationSystemTestCase
  test "a member mints a token and sees it once" do
    sign_in_directly(users(:member))
    visit settings_tokens_url

    assert_text "No tokens yet."
    assert_selector "#new-access-token[open]"
    assert_field "Current password", type: "password", with: ""
    fill_in "Name", with: "CI runner"
    fill_in "Current password", with: "password"
    click_button "Create token"

    # Wait for the POST's replacement document before reading its text.
    assert_field "New access token", readonly: true
    assert_text "you won't be able to see it again"
    secret = find("input[aria-label='New access token']").value
    assert secret.start_with?("sk-cybros-api-v1-")

    click_link "Done"
    assert_text "CI runner"
    assert_no_field "Current password"
    find("#new-access-token summary", text: "New token").send_keys(:enter)
    assert_field "Current password", type: "password", with: ""
    assert_no_field "New access token", visible: :all
    assert_no_text "sk-cybros-api-v1-"
  end
end

class MobileAccessTokenJourneyTest < MobileSystemTestCase
  test "the token inventory remains visible while an invalid creation reopens the form" do
    member = users(:member)
    create_access_token_fixture(user: member, name: "Existing token")
    sign_in_directly(member)
    visit settings_tokens_url

    assert_text "Existing token"
    assert_no_field "Current password"
    find("#new-access-token summary", text: "New token").click
    fill_in "Name", with: "New CI token"
    fill_in "Current password", with: "wrong"
    click_button "Create token"

    assert_selector "#new-access-token[open]"
    assert_text "Current password is invalid"
    assert_field "Name", with: "New CI token"
    assert_field "Current password", with: ""
    assert_text "Existing token"
    assert_no_field "New access token", visible: :all
  end
end
