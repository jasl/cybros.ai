require "test_helper"

Capybara.enable_aria_label = true
Capybara.default_max_wait_time = 10

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  parallelize(workers: 1)

  # Browser journeys exercise production CSRF checks without changing the
  # default for request tests that may share this process.
  setup do
    @previous_forgery_protection = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
  end

  teardown { ActionController::Base.allow_forgery_protection = @previous_forgery_protection }

  DESKTOP_SIZE = [1400, 1400].freeze
  MOBILE_SIZE = [500, 844].freeze

  # Chrome's leaked-password dialog for fixture credentials blocks native page input.
  if ENV["CAPYBARA_SERVER_PORT"]
    served_by host: "rails-app", port: ENV["CAPYBARA_SERVER_PORT"]

    driven_by :selenium, using: :headless_chrome, screen_size: DESKTOP_SIZE, options: {
      browser: :remote,
      url: "http://#{ENV["SELENIUM_HOST"]}:4444",
    } do |options|
      options.add_preference("profile.password_manager_leak_detection", false)
    end
  else
    driven_by :selenium, using: :headless_chrome, screen_size: DESKTOP_SIZE do |options|
      options.binary = ENV["SE_BROWSER_PATH"] if ENV["SE_BROWSER_PATH"]
      options.add_preference("profile.password_manager_leak_detection", false)
    end
  end

  def after_teardown
    discard_browser_session
  ensure
    super
  end

  private

    def discard_browser_session
      session = page
      # Chrome 158 rejects the wildcard origin in Capybara's storage reset.
      # Close the disposable browser first so Capybara can still drain requests and report server errors.
      session.driver.quit
      session.reset_session!
    ensure
      session&.quit
    end

    def assert_focused(selector, message)
      assert page.has_css?("#{selector}:focus"), message
    end

    def choose_settings_section(label)
      within("nav[aria-label='Settings']") do
        find("summary").click
        click_link label, exact: true
      end
    end

    def open_user_menu
      find("summary[aria-label='Account menu']").click
      assert_selector ".account-menu[open]"
    end

    def close_user_menu_with_escape(from: nil)
      (from || find("summary[aria-label='Account menu']")).send_keys(:escape)
      assert_no_selector ".account-menu[open]"
    end

    def close_user_menu_by_outside_click
      find("main#main").click
      assert_no_selector ".account-menu[open]"
    end

    def confirm_through_dialog
      yield
      find("#turbo-confirm[open] button[value='confirm']").click
      assert_no_selector "#turbo-confirm[open]"
    end

    def sign_in_directly(user)
      session = create_browser_session(user.identity)
      cookie_jar = ActionDispatch::TestRequest.create.cookie_jar
      cookie_jar.signed[:session_id] = session.public_id

      visit rails_health_check_url
      page.driver.browser.manage.add_cookie(name: "session_id", value: cookie_jar[:session_id])
    end
end

class MobileSystemTestCase < ApplicationSystemTestCase
  if ENV["CAPYBARA_SERVER_PORT"]
    driven_by :selenium, using: :headless_chrome, screen_size: MOBILE_SIZE, options: {
      name: :mobile_headless_chrome,
      browser: :remote,
      url: "http://#{ENV["SELENIUM_HOST"]}:4444",
    } do |options|
      options.add_preference("profile.password_manager_leak_detection", false)
    end
  else
    driven_by :selenium, using: :headless_chrome, screen_size: MOBILE_SIZE,
      options: { name: :mobile_headless_chrome } do |options|
      options.binary = ENV["SE_BROWSER_PATH"] if ENV["SE_BROWSER_PATH"]
      options.add_preference("profile.password_manager_leak_detection", false)
    end
  end

  private

    def open_mobile_sidebar
      click_button "Open sidebar"
      wait_for_drawer(open: true)
    end

    def close_mobile_sidebar_via_overlay
      find("dialog:modal form[method=dialog] button").click
      wait_for_drawer(open: false)
    end

    def wait_for_drawer(open:)
      if open
        assert_selector "dialog:modal[aria-label='Primary']"
      else
        assert_no_selector "dialog:modal[aria-label='Primary']"
      end
    end
end
