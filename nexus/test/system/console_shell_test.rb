require "application_system_test_case"

class ConsoleShellTest < ApplicationSystemTestCase
  setup do
    @user = users(:member)
    sign_in_directly(@user)
    visit root_url
    assert_selector "main h1", text: "Overview"
  end

  test "user menu keeps inside clicks open and closes accessibly" do
    @user.identity.update!(email: "directory-member-with-a-long-address@example.com")
    visit root_url
    assert_no_button "Sign out"

    open_user_menu
    # Scope to the popup: the summary row also shows the email, so an
    # unscoped assertion could not catch a broken identity header.
    within ".account-menu[open]" do
      assert_text @user.email
      assert find("p", text: @user.email).evaluate_script("this.scrollWidth <= this.clientWidth"),
        "the full address must be readable in the expanded menu"
      assert_button "Sign out"
    end

    find(".account-menu[open] p", text: @user.email).click
    assert_selector ".account-menu[open]"

    # Escape while focus is deep inside the menu must close it and hand
    # focus back to the trigger, not strand it on <body>.
    close_user_menu_with_escape(from: find(".account-menu[open] form button"))
    assert_no_button "Sign out"
    assert_focused "summary[aria-label='Account menu']",
      "focus should return to the user menu trigger after Escape"

    open_user_menu
    within(".account-menu") { assert_button "Sign out" }

    close_user_menu_by_outside_click
    assert_no_button "Sign out"
  end

  test "desktop sidebar persists its collapse state across requests" do
    within "aside" do
      assert_link "Overview"
      assert_link "Settings"
      assert_no_link "Administration"
    end
    assert_no_button "Open sidebar"
    # Pin the authenticated layout's Turbo cache opt-out: history restores
    # must revalidate against the server.
    assert_selector "meta[name='turbo-cache-control'][content='no-cache']", visible: false

    click_button "Collapse sidebar"
    assert_no_link "Overview"
    assert_button "Expand sidebar"
    open_user_menu
    assert_button "Sign out"
    close_user_menu_with_escape

    visit root_url
    assert_selector "main h1", text: "Overview"
    assert_no_link "Overview"

    click_button "Expand sidebar"
    within "aside" do
      assert_link "Overview"
    end
    assert_no_button "Expand sidebar"

    # Expanding must persist too: a fresh request re-renders from the cookie.
    visit root_url
    assert_selector "main h1", text: "Overview"
    within "aside" do
      assert_link "Overview"
    end
    assert_no_button "Expand sidebar"
  end
end

class ConsoleShellSettingsAndThemeTest < ApplicationSystemTestCase
  setup do
    @user = users(:member)
    sign_in_directly(@user)
    visit root_url
    assert_selector "main h1", text: "Overview"
  end

  test "workspace switching stays reachable when the sidebar is collapsed" do
    workspace = workspaces(:shared)
    workspace.update!(name: "运营工作区 · " + "Workspace" * 6)
    visit workspace_path(workspace)
    assert_operator find_button("Collapse sidebar").rect.width, :>=, 32
    summary = find("#desktop-sidebar summary", text: workspace.name)
    summary.click
    within("#desktop-sidebar details[open]") do
      assert_link workspace.name, href: workspace_path(workspace)
      assert_no_link workspaces(:personal).name, href: workspace_path(workspaces(:personal))
    end
    summary.send_keys(:escape)
    click_button "Collapse sidebar"
    find("header summary", text: workspace.name).click
    within("header details[open]") { click_link "All workspaces" }
    assert_current_path workspaces_path
  end

  test "the appearance menu pins a theme that survives a fresh request" do
    open_user_menu
    click_button "Dark"
    assert page.evaluate_script("document.documentElement.dataset.theme === 'dark'")

    visit root_url
    assert_selector "main h1", text: "Overview"
    assert page.evaluate_script("document.documentElement.dataset.theme === 'dark'"),
      "the server should render the pinned theme on a fresh request"

    click_button "Collapse sidebar"
    open_user_menu
    assert_selector "button[aria-pressed='true']", text: "Dark"
    click_button "System"
    assert page.evaluate_script("!('theme' in document.documentElement.dataset)")
  end
end

class MobileConsoleShellTest < MobileSystemTestCase
  setup do
    @user = users(:member)
    sign_in_directly(@user)
    visit root_url
    assert_selector "main h1", text: "Overview"
    assert_selector "header nav[aria-label='Breadcrumb']"
  end

  test "mobile drawer preserves interaction, focus, navigation, and breakpoint semantics" do
    assert_no_link "Overview"

    open_user_menu
    within(".account-menu[open]") do
      assert_button "Sign out"
      click_button "Dark"
      assert_selector "button[aria-pressed=true] span", count: 1
      assert_no_selector "button[aria-pressed=false] span"
      assert_equal "true", find_button("Dark")["aria-pressed"]
    end
    close_user_menu_with_escape(from: find_button("Dark"))

    open_mobile_sidebar
    within "aside" do
      assert_link "Overview"
    end

    close_mobile_sidebar_via_overlay
    assert_no_link "Overview"

    find_button("Open sidebar").send_keys(:enter)
    wait_for_drawer(open: true)
    assert_focused "button[aria-label='Close sidebar']", "opening the drawer should focus its close button"
    assert_equal "true", find_button("Open sidebar", visible: :all)["aria-expanded"]

    # showModal() makes the background inert, including the header account menu.
    find_button("Close sidebar").send_keys([:shift, :tab])
    assert_focused "dialog:modal a", "keyboard focus should stay inside the open drawer"
    page.send_keys(:escape)
    wait_for_drawer(open: false)
    assert_focused "button[aria-label='Open sidebar']", "closing the drawer should restore focus to its opener"
    assert_equal "false", find_button("Open sidebar")["aria-expanded"]

    find_button("Open sidebar").send_keys(:space)
    wait_for_drawer(open: true)
    find_button("Close sidebar").send_keys(:enter)
    wait_for_drawer(open: false)

    open_mobile_sidebar
    click_link "Overview"

    # The drawer link disappearing is what proves the post-navigation reset;
    # it cannot pass before the Turbo visit closes the modal.
    assert_no_link "Overview"
    assert_selector "main h1", text: "Overview"
    assert_button "Open sidebar"

    page.driver.browser.manage.add_cookie(name: "sidebar_collapsed", value: "1")
    visit root_url

    assert_selector "main h1", text: "Overview"
    assert_button "Open sidebar"
    assert_no_button "Expand sidebar"

    open_mobile_sidebar
    within "aside" do
      assert_link "Overview"
    end
  end
end
