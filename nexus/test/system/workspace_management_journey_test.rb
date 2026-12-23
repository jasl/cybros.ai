require "application_system_test_case"

class WorkspaceManagementJourneyTest < ApplicationSystemTestCase
  test "workspace settings sit beside the heading on desktop and below a long title on phones" do
    workspace = workspaces(:shared)
    sign_in_directly(users(:owner))
    visit workspace_url(workspace)
    title = find("main h1", text: workspace.name)
    settings = find("main header a[href='#{workspace_settings_path(workspace)}']")
    assert_operator settings.rect.x, :>, title.rect.x + title.rect.width
    assert_operator settings.rect.y, :<, title.rect.y + title.rect.height

    workspace.update!(name: "运营工作区 · " + "BuildReadiness" * 4)
    browser = page.driver.browser
    browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, mobile: true, deviceScaleFactor: 1)
    browser.manage.add_cookie(name: "locale", value: "zh-CN")
    visit workspace_url(workspace)
    assert_selector "html[lang='zh-CN']"
    title = find("main h1", text: workspace.name)
    settings = find("main header a[href='#{workspace_settings_path(workspace)}']")
    assert_operator settings.rect.y, :>=, title.rect.y + title.rect.height
    assert_equal 390, page.evaluate_script("document.documentElement.scrollWidth")
    settings.click
    assert_current_path workspace_settings_path(workspace)
  end

  test "the owner can rename one of two agent workspaces with the same name" do
    workspace = workspaces(:dedicated)
    duplicate = travel_to(workspace.created_at - 1.day) do
      Workspaces::Create.call(creator: workspace.creator, name: workspace.name).workspace
    end
    sign_in_directly(workspace.owner)
    visit workspaces_url

    date = I18n.l(workspace.created_at.to_date, format: :long)
    duplicate_date = I18n.l(duplicate.created_at.to_date, format: :long)
    assert_link "Settings for #{duplicate.name} (created #{duplicate_date})", href: workspace_settings_path(duplicate)
    click_link "Settings for #{workspace.name} (created #{date})"

    assert_current_path workspace_settings_path(workspace)
    assert_field "Name", with: workspace.name
    fill_in "Name", with: "Renamed agent workspace"
    click_button "Save changes"

    assert_current_path workspace_settings_path(workspace)
    assert_selector "h1", text: "Renamed agent workspace"
    assert_text "Agent workspace"

    visit workspaces_url
    assert_link "Renamed agent workspace", href: workspace_path(workspace)
    assert_link duplicate.name, href: workspace_path(duplicate)
  end

  test "confirm dialogs stay keyboard operable and Escape backs out safely" do
    workspace = workspaces(:shared)
    sign_in_directly(users(:owner))
    visit workspace_url(workspace.public_id)
    within("main") { click_link "Settings" }

    click_button "Archive"
    within("#turbo-confirm[open]") do
      assert_text "Archive Shared?"
      find_button("Cancel").send_keys(:escape)
    end
    assert_no_selector "#turbo-confirm[open]"
    assert_no_text "Archive accepted"
    assert_predicate workspace.reload, :active?

    click_button "Archive"
    within("#turbo-confirm[open]") do
      find("button[value='confirm']").send_keys(:enter)
    end
    assert_text "Archive accepted"
    assert_equal "archived", workspace.reload.state
  end
end

class MobileWorkspaceManagementJourneyTest < MobileSystemTestCase
  test "workspace list and detail controls stay within the phone viewport" do
    workspaces(:shared).update!(access_mode: :private)
    sign_in_directly(users(:member))

    visit workspaces_url

    assert_text "No workspaces yet"
    assert_text "Create a workspace for your data"
    assert_link "New workspace"
    viewport_width = page.evaluate_script("document.documentElement.clientWidth")
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"),
      :<=, viewport_width + 1, "the empty state must not scroll horizontally"

    owner = users(:owner)
    workspace = accounts(:cybros).workspaces.create!(
      creator: owner, owner: owner, name: "W" * Workspace::NAME_MAX_LENGTH
    )
    sign_in_directly(owner)
    visit workspaces_url
    within("tr[data-workspace-id='#{workspace.public_id}']") do
      click_link "Settings for #{workspace.name}"
    end
    assert_current_path workspace_settings_path(workspace)
    assert_field "Name", with: workspace.name

    assert_button "Archive"
    viewport_width = page.evaluate_script("document.documentElement.clientWidth")
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"),
      :<=, viewport_width + 1, "the page must not scroll horizontally"
    bounds = page.evaluate_script(<<~JAVASCRIPT, find_button("Delete"))
      (() => {
        const rect = arguments[0].getBoundingClientRect()
        return { left: rect.left, right: rect.right }
      })()
    JAVASCRIPT
    assert_operator bounds.fetch("left"), :>=, 0
    assert_operator bounds.fetch("right"), :<=, viewport_width
  end
end
