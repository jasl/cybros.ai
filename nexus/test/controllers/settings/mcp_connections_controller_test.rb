require "test_helper"

class Settings::McpConnectionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @connection = mcp_connections(:notes)
    sign_in_as users(:member)
  end

  test "the owner can inspect the catalog and manage the connection and credential" do
    get settings_mcp_connections_path
    assert_response :success
    assert_select "a", text: "Work notes"
    assert_select "li dl" do
      assert_select "dt", text: "External account label"
      assert_select "dd", text: "Work account"
      assert_select "dt", text: "Authentication"
      assert_select "dd", text: "No authentication"
    end
    get settings_mcp_connection_path(@connection)
    assert_response :success
    assert_select "form[aria-labelledby='connection-settings-heading'] input[name='mcp_connection[lock_version]']"
    assert_select "section[aria-labelledby='connection-tools-heading']" do
      assert_select "h2", text: "Available tools"
      assert_select "li p", text: "search"
      assert_select "form[action=?] button", settings_mcp_connection_catalog_refresh_path(@connection), text: "Discover tools"
    end
    assert_select "input[name='mcp_connection[allowed_tool_names][]']", count: 0
    assert_select "a", text: "Manage Agent access", count: 0
    get settings_mcp_connection_credential_path(@connection)
    assert_response :success
    assert_select "form[aria-labelledby=replace-credential-heading] input[type=password]"
    assert_select "input[type='password'][value]", count: 0
  end

  test "creating without authentication ignores the empty browser password field" do
    post settings_mcp_connections_path, params: { mcp_connection: {
      name: "Public service", endpoint_url: "https://public.example.test/mcp", auth_type: "none", bearer_token: "",
    } }
    assert_response :redirect
    connection = users(:member).mcp_connections.find_by!(name: "Public service")
    assert_equal "none", connection.auth_type
    assert_nil connection.bearer_token
  end

  test "OAuth connection pages replace a prior document's referrer policy before native authorization" do
    connection = users(:member).mcp_connections.create!(name: "OAuth service",
      endpoint_url: "https://oauth.example.test/mcp", auth_type: "oauth")

    get settings_mcp_connection_path(connection)

    assert_response :success
    assert_equal "same-origin", response.headers["Referrer-Policy"]
    assert_select "meta[name='turbo-visit-control'][content='reload']"
    assert_select "form[action='#{settings_mcp_connection_authorization_path(connection)}'][data-turbo='false']"

    patch settings_mcp_connection_path(connection), params: { mcp_connection: {
      lock_version: 0, name: "", enabled: "0", account_label: "New label",
    } }

    assert_response :unprocessable_entity
    assert_select "h1", text: "OAuth service"
    assert_select "form[action=?] button:not([disabled])", settings_mcp_connection_authorization_path(connection)
    assert_select "input[type=checkbox][name='mcp_connection[enabled]']:not([checked])"
    assert_select "details#connection-settings[open] form [role=alert]"
    assert_select "input[name='mcp_connection[account_label]'][value='New label']"
    assert_select "dd", text: "New label", count: 0
    assert_predicate connection.reload, :enabled?
    assert_nil connection.account_label
    assert_select "meta[name='turbo-visit-control'][content='reload']", count: 0
    assert_select "input[name='mcp_connection[name]'][value=''][aria-invalid=true][aria-describedby=?]", "mcp_connection_name_errors"
    assert_select "#mcp_connection_name_errors .field-error"
    assert_select "[role=alert]", count: 1 do
      assert_select "p", text: I18n.t("mcp_connections.errors.invalid")
      assert_select "li", text: /Name/
    end
  end

  test "OAuth notices survive the Turbo fetch and are consumed by the document reload" do
    post settings_mcp_connections_path, params: { mcp_connection: {
      name: "OAuth service", endpoint_url: "https://oauth.example.test/mcp", auth_type: "oauth",
    } }
    assert_response :redirect
    location = response.location

    get location, headers: { "X-Turbo-Request-Id" => "oauth-connection-created" }
    assert_response :success
    assert_select "[role=alert]", text: I18n.t("mcp_connections.saved")

    get location
    assert_response :success
    assert_select "[role=alert]", text: I18n.t("mcp_connections.saved")

    get location
    assert_response :success
    assert_select "[role=alert]", text: I18n.t("mcp_connections.saved"), count: 0
  end

  test "disabling a connection preserves its catalog" do
    tools = @connection.tools_catalog
    patch settings_mcp_connection_path(@connection), params: { mcp_connection: { lock_version: 0, enabled: "0" } }
    assert_response :redirect
    assert_not @connection.reload.enabled?
    assert_equal tools, @connection.tools_catalog

    follow_redirect!

    assert_select "details#connection-settings[open] ~ section[aria-labelledby='connection-tools-heading']"
    assert_select "details#connection-settings[open] input[type=checkbox]:not([checked])"
    assert_select "button[disabled]", text: "Discover tools"
  end

  test "a different Human cannot read the owner's settings" do
    sign_out
    sign_in_as users(:owner)
    get settings_mcp_connection_path(@connection)
    assert_response :not_found
  end
end
