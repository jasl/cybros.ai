require "test_helper"

class OAuth::ApplicationAuthorizationTest < ActionDispatch::IntegrationTest
  VERIFIER = "v" * 43
  CALLBACK = "http://127.0.0.1:7777/auth/callback".freeze
  CLAIMS = {
    client_id: OAuth::APPLICATION_CLIENT_ID,
    agent_identifier: "application-installation",
    agent_display_name: "Application",
    executor_display_name: "Application executor",
  }.freeze

  setup do
    sign_in_as users(:member)
  end

  test "native code consent retains same-origin request context without caching or cross-origin referrers" do
    get oauth_authorize_path, params: code_request(return_to: oauth_authorize_path)

    assert_response :success
    assert_equal "same-origin", response.headers["Referrer-Policy"]
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_select "meta[name='turbo-cache-control'][content='no-cache']"
    assert_select "meta[name='turbo-visit-control'][content='reload']"
    assert_select "form[action=?][data-turbo='false']", oauth_authorize_path
  end

  test "combined code consent explains application-private Runner assignment without a sharing choice" do
    sign_out
    sign_in_as users(:owner)
    get oauth_authorize_path, params: code_request(
      registration_identifier: "application-runner", runner_display_name: "Hidden runner name"
    )

    assert_response :bad_request
    assert_nil response.headers["Location"]
  end

  test "adding a Runner through code consent fixes its application assignment and hides sharing" do
    sign_out
    sign_in_as users(:owner)
    get oauth_authorize_path, params: code_request(
      agent_identifier: nil, agent_display_name: nil, executor_display_name: nil,
      registration_identifier: "added-application-runner", runner_display_name: "Hidden runner name",
      assignment_agent_public_id: users(:agent).public_id
    )

    assert_response :bad_request
    assert_nil response.headers["Location"]
  end

  test "standalone code consent offers sharing only for a fresh Runner and renders the existing scope on reconnect" do
    sign_out
    sign_in_as users(:owner)
    claims = code_request(
      agent_identifier: nil, agent_display_name: nil, executor_display_name: nil,
      registration_identifier: "standalone-runner", runner_display_name: "Runner"
    )
    get oauth_authorize_path, params: claims

    assert_response :success
    assert_select "input[name=account_wide]:not([checked])"
    assert_select "p", text: /private to this application/, count: 0

    runner = connect_runner(manager: users(:owner), registration_identifier: "standalone-runner",
      assignment_scope: :account_wide).executor_access_token.executor
    get oauth_authorize_path, params: claims

    assert_response :success
    assert_select "dl > div", count: 1 do
      assert_select "dt", text: "Assignment scope"
      assert_select "dd span", text: "Account-wide"
    end
    assert_select "input[name=account_wide]", count: 0
    assert_select "input[name=expected_live_runner][value=?]", runner.public_id
  end

  test "code login mints Human and application authority after consent" do
    code = approve_code
    assert_no_difference -> { AccessToken.count } do
      exchange(code, code_verifier: "wrong" * 10)
    end
    assert_equal "invalid_grant", response.parsed_body.fetch("error")

    assert_difference -> { RefreshTokenFamily.count }, 2 do
      exchange(code)
    end
    assert_response :success
    credentials = response.parsed_body
    assert_equal "platform", credentials.fetch("plane")
    assert_equal "application", credentials.fetch("scope")
    assert_equal users(:member).public_id, credentials.dig("user", "public_id")
    assert_equal "member", credentials.dig("agent", "plane")
    assert_nil credentials["runner"]
    assert credentials.dig("agent", "executor_access_token")
    agent = User.find_by!(public_id: credentials.fetch("agent_public_id"))
    assert_equal users(:member), agent.steward
    assert_equal "no-store", response.headers["Cache-Control"]

    get api_v1_profile_path, headers: bearer(credentials.fetch("access_token"))
    assert_response :success
    get "/api/v1/admin/model_providers", headers: bearer(credentials.fetch("access_token"))
    assert_response :forbidden
    get agent_api_v1_profile_path, headers: bearer(credentials.fetch("access_token"))
    assert_response :unauthorized

    assert_no_difference -> { AccessToken.count } do
      exchange(code)
    end
    assert_equal "invalid_grant", response.parsed_body.fetch("error")
  end

  test "registered callbacks PKCE and state are required before redirect or issuance" do
    [
      { redirect_uri: "https://elsewhere.example/callback" },
      { redirect_uri: "http://127.0.0.1:7777/auth/callback/extra" },
      { code_challenge_method: "plain" },
      { state: "" },
    ].each do |overrides|
      assert_no_difference -> { DeviceAuthorization.count } do
        get oauth_authorize_path, params: code_request(overrides)
      end
      assert_response :bad_request
      assert_nil response.headers["Location"]
    end
  end

  test "loopback and private network callbacks work by default on different hosts and ports" do
    with_oauth_environment("NEXUS_OAUTH_REDIRECT_URIS" => nil, "NEXUS_OAUTH_ALLOW_HTTP" => nil) do
      %w[
        http://127.0.0.1:7778/auth/callback http://localhost:8888/auth/callback
        http://[::1]:7777/auth/callback http://10.0.0.115:7777/auth/callback
        http://172.16.0.1:8080/auth/callback http://172.31.255.254/auth/callback
        http://192.168.1.15:9999/auth/callback http://[fd12:3456::1]:7777/auth/callback
        https://192.168.1.15/auth/callback
      ].each do |callback|
        get oauth_authorize_path, params: code_request(redirect_uri: callback)
        assert_response :success, callback
      end
    end
  end

  test "default callback policy rejects public destinations and malformed local callbacks before issuance" do
    with_oauth_environment("NEXUS_OAUTH_REDIRECT_URIS" => nil, "NEXUS_OAUTH_ALLOW_HTTP" => "true") do
      %w[
        https://example.com/auth/callback http://8.8.8.8/auth/callback
        http://172.15.255.255/auth/callback http://172.32.0.1/auth/callback
        http://192.169.1.1/auth/callback http://[2001:db8::1]/auth/callback
        http://10.0.0.1.example.com/auth/callback http://localhost.example.com/auth/callback
        http://user@10.0.0.1/auth/callback http://10.0.0.1/auth/callback#fragment
        http://10.0.0.1/auth/callback?next=elsewhere http://10.0.0.1/other
        http://10.0.0.1:0/auth/callback http://10.0.0.1:65536/auth/callback
        ftp://10.0.0.1/auth/callback
      ].each do |callback|
        assert_no_difference -> { DeviceAuthorization.count } do
          get oauth_authorize_path, params: code_request(redirect_uri: callback)
        end
        assert_response :bad_request, callback
        assert_nil response.headers["Location"], callback
      end
    end
  end

  test "an explicit callback list replaces the default private network policy" do
    with_oauth_environment(
      "NEXUS_OAUTH_REDIRECT_URIS" => '["http://10.0.0.115:7777/auth/callback"]',
      "NEXUS_OAUTH_ALLOW_HTTP" => nil
    ) do
      get oauth_authorize_path, params: code_request(redirect_uri: "http://10.0.0.115:7777/auth/callback")
      assert_response :success
      get oauth_authorize_path, params: code_request(redirect_uri: "http://10.0.0.116:7777/auth/callback")
      assert_response :bad_request
    end
  end

  test "explicit non-private HTTP callbacks still require the deployment exception" do
    with_oauth_environment(
      "NEXUS_OAUTH_REDIRECT_URIS" => '["http://home.local:7777/auth/callback"]',
      "NEXUS_OAUTH_ALLOW_HTTP" => nil
    ) do
      get oauth_authorize_path, params: code_request(redirect_uri: "http://home.local:7777/auth/callback")
      assert_response :bad_request
      ENV["NEXUS_OAUTH_ALLOW_HTTP"] = "true"
      get oauth_authorize_path, params: code_request(redirect_uri: "http://home.local:7777/auth/callback")
      assert_response :success
    end
  end

  test "private network code exchange remains bound to its exact callback and verifier" do
    with_oauth_environment("NEXUS_OAUTH_REDIRECT_URIS" => nil, "NEXUS_OAUTH_ALLOW_HTTP" => nil) do
      callback = "http://10.0.0.115:8888/auth/callback"
      code = approve_code(redirect_uri: callback)
      [
        { redirect_uri: "http://10.0.0.116:8888/auth/callback" },
        { redirect_uri: "http://10.0.0.115:7777/auth/callback" },
        { redirect_uri: callback, code_verifier: "wrong" * 10 },
      ].each do |overrides|
        assert_no_difference -> { AccessToken.count } do
          exchange(code, **overrides)
        end
        assert_equal "invalid_grant", response.parsed_body.fetch("error")
      end
      exchange(code, redirect_uri: callback)
      assert_response :success
    end
  end

  test "code exchange is bound to the client redirect and grant type" do
    code = approve_code
    [
      { redirect_uri: "http://localhost:7777/auth/callback" },
      { grant_type: OAuth::DEVICE_GRANT_TYPE, device_code: code },
    ].each do |overrides|
      assert_no_difference -> { AccessToken.count } do
        exchange(code, **overrides)
      end
      assert_equal "invalid_grant", response.parsed_body.fetch("error")
    end
    exchange(code)
    assert_response :success
  end

  test "routine login preserves the existing Agent credential epoch and credentials" do
    exchange(approve_code)
    original = response.parsed_body
    agent = User.find_by!(public_id: original.fetch("agent_public_id"))
    executor = agent.executors.sole
    epoch = executor.credential_epoch

    assert_difference -> { RefreshTokenFamily.count }, 1 do
      exchange(approve_code(connection_mode: "login"))
    end
    assert_response :success
    login = response.parsed_body
    assert_equal agent.public_id, login.fetch("agent_public_id")
    refute login.key?("agent")
    refute login.key?("runner")
    assert_equal epoch, executor.reload.credential_epoch
    assert AccessToken.authenticate_token(original.dig("agent", "access_token"))
    assert AccessToken.authenticate_executor_token(original.dig("agent", "executor_access_token"))
  end

  test "an instance already bound through the connector cannot authorize another Human" do
    assert_no_difference [-> { User.count }, -> { AccessToken.count }, -> { RefreshTokenFamily.count }] do
      post oauth_authorize_path, params: code_request(agent_identifier: users(:agent).agent_identifier)
    end
    assert_response :see_other
    query = URI.decode_www_form(URI(response.location).query).to_h
    assert_equal "access_denied", query.fetch("error")
    assert_equal "agent_already_bound", query.fetch("error_description")
    assert_equal users(:owner), users(:agent).reload.steward
  end

  test "Human role changes affect admin requests while personal settings stay available" do
    assert_equal :role_changed, users(:member).change_role(to: :admin)
    exchange(approve_code)
    credentials = response.parsed_body
    get "/api/v1/admin/model_providers", headers: bearer(credentials.fetch("access_token"))
    assert_response :success
    assert_equal :role_changed, users(:member).reload.change_role(to: :member)
    get api_v1_profile_path, headers: bearer(credentials.fetch("access_token"))
    assert_response :success
    get "/api/v1/admin/model_providers", headers: bearer(credentials.fetch("access_token"))
    assert_response :forbidden
  end

  test "a stale Human refresh revokes its successor without revoking the Agent" do
    exchange(approve_code)
    original = response.parsed_body
    refresh(original.fetch("refresh_token"))
    successor = response.parsed_body
    refresh(original.fetch("refresh_token"))
    assert_equal "invalid_grant", response.parsed_body.fetch("error")
    get api_v1_profile_path, headers: bearer(successor.fetch("access_token"))
    assert_response :unauthorized
    assert AccessToken.authenticate_token(original.dig("agent", "access_token"))
  end

  test "authorization codes and verifiers are filtered from request and redirect logs" do
    code = approve_code
    assert response.filtered_location.include?("code=[FILTERED]")
    exchange(code)
    assert_equal "[FILTERED]", request.filtered_parameters.fetch("code")
    assert_equal "[FILTERED]", request.filtered_parameters.fetch("code_verifier")
  end

  test "Human refresh rotates alone and family revocation fences all its credentials" do
    exchange(approve_code)
    original = response.parsed_body
    refresh(original.fetch("refresh_token"))
    assert_response :success
    rotated = response.parsed_body
    assert_equal "platform", rotated.fetch("plane")
    refute rotated.key?("agent")
    refute rotated.key?("runner")

    post oauth_revoke_path, params: { client_id: OAuth::APPLICATION_CLIENT_ID, token: rotated.fetch("refresh_token") }
    assert_response :success
    get api_v1_profile_path, headers: bearer(rotated.fetch("access_token"))
    assert_response :unauthorized
    refresh(rotated.fetch("refresh_token"))
    assert_equal "invalid_grant", response.parsed_body.fetch("error")
    assert AccessToken.authenticate_token(original.dig("agent", "access_token"))
  end

  test "steward transfer immediately fences the previous Human application session and refresh" do
    exchange(approve_code)
    credentials = response.parsed_body
    agent = User.find_by!(public_id: credentials.fetch("agent_public_id"))
    assert_equal :changed, agent.change_steward(to: users(:owner))

    get api_v1_profile_path, headers: bearer(credentials.fetch("access_token"))
    assert_response :unauthorized
    refresh(credentials.fetch("refresh_token"))
    assert_equal "invalid_grant", response.parsed_body.fetch("error")
  end

  test "identity recovery cannot revive a Human refresh" do
    exchange(approve_code)
    credentials = response.parsed_body
    identity = users(:member).identity
    identity.update!(credential_recovery_generation: identity.credential_recovery_generation + 1)
    get api_v1_profile_path, headers: bearer(credentials.fetch("access_token"))
    assert_response :unauthorized
    refresh(credentials.fetch("refresh_token"))
    assert_equal "invalid_grant", response.parsed_body.fetch("error")
  end

  test "Device Flow grants the same Human login and Agent bundle" do
    post oauth_device_authorization_path, params: CLAIMS
    issued = response.parsed_body
    post oauth_device_verification_path, params: { verification: { user_code: issued.fetch("user_code") } }
    grant = DeviceAuthorization.find_by_device_code(issued.fetch("device_code"))
    post oauth_device_grant_connection_path(grant)
    post oauth_token_path, params: {
      client_id: OAuth::APPLICATION_CLIENT_ID, grant_type: OAuth::DEVICE_GRANT_TYPE,
      device_code: issued.fetch("device_code"),
    }
    assert_response :success
    assert_equal "platform", response.parsed_body.fetch("plane")
    assert_equal "member", response.parsed_body.dig("agent", "plane")
  end

  test "runner-only application code login keeps the Runner transport separate" do
    claims = code_request.except(:agent_identifier, :agent_display_name, :executor_display_name)
      .merge(registration_identifier: "standalone-runner", runner_display_name: "Runner", expected_live_runner: "absent")
    post oauth_authorize_path, params: claims
    code = URI.decode_www_form(URI(response.location).query).to_h.fetch("code")
    exchange(code)
    assert_response :success
    credentials = response.parsed_body
    assert_equal "platform", credentials.fetch("plane")
    assert_equal "executor_transport", credentials.dig("runner", "plane")
    refute credentials.key?("agent")
    refute credentials.key?("agent_public_id")
  end

  test "first boot retains the authorization request without exposing the setup capability" do
    sign_out
    Account.destroy_all
    with_oauth_environment("NEXUS_SETUP_SECRET" => "synthetic-private-setup") do
      get oauth_authorize_path, params: code_request
      assert_response :redirect
      target = URI.decode_www_form(URI(response.location).query).to_h.fetch("return_to")
      assert target.start_with?(oauth_authorize_path)
      follow_redirect!
      assert_response :success
      refute_includes response.body, "synthetic-private-setup"
      assert_select "input[name=return_to][value=?]", target
      setup = {
        display_name: "Founder", email: "founder@example.test",
        password: "long-enough-password", password_confirmation: "long-enough-password",
      }
      assert_no_difference -> { Account.count } do
        post setup_path, params: { setup: setup, return_to: target }
      end
      assert_response :unprocessable_entity
      post setup_path, params: { setup: setup, return_to: target, setup_secret: "synthetic-private-setup" }
      assert_redirected_to target
      follow_redirect!
      assert_response :success
      assert_select "button", text: "Continue"
      post oauth_authorize_path, params: code_request
      code = URI.decode_www_form(URI(response.location).query).to_h.fetch("code")
      exchange(code)
      assert_response :success
      assert_equal Account.sole.owner.public_id, response.parsed_body.dig("user", "public_id")
    end
  end

  test "Device initiation before first boot returns a public setup URL and no capability" do
    sign_out
    Account.destroy_all
    with_oauth_environment("NEXUS_SETUP_SECRET" => "synthetic-private-setup") do
      post oauth_device_authorization_path, params: CLAIMS
      assert_response :conflict
      assert_equal "initialization_required", response.parsed_body.fetch("error")
      assert_equal setup_url, response.parsed_body.fetch("initialization_uri")
      refute_includes response.body, "synthetic-private-setup"
    end
  end

  private

    def code_request(overrides = {})
      CLAIMS.merge(
        response_type: "code", redirect_uri: CALLBACK, state: "browser-transaction",
        code_challenge: Base64.urlsafe_encode64(Digest::SHA256.digest(VERIFIER), padding: false),
        code_challenge_method: "S256"
      ).merge(overrides)
    end

  public

    test "RFC 6598 Tailscale and CGNAT callback addresses are accepted as private network hosts" do
      with_oauth_environment("NEXUS_OAUTH_REDIRECT_URIS" => nil, "NEXUS_OAUTH_ALLOW_HTTP" => nil) do
        assert OAuth::Client.redirect_allowed?("http://100.100.10.20:7777/auth/callback")
        assert OAuth::Client.redirect_allowed?("http://192.168.1.50:7777/auth/callback")
        assert_not OAuth::Client.redirect_allowed?("http://203.0.113.10:7777/auth/callback")
      end
    end

  private

    def approve_code(**overrides)
      get oauth_authorize_path, params: code_request(overrides)
      assert_response :success
      post oauth_authorize_path, params: code_request(overrides)
      assert_response :see_other
      query = URI.decode_www_form(URI(response.location).query).to_h
      assert_equal "browser-transaction", query.fetch("state")
      query.fetch("code")
    end

    def exchange(code, **overrides)
      post oauth_token_path, params: {
        client_id: OAuth::APPLICATION_CLIENT_ID, grant_type: "authorization_code",
        code: code, code_verifier: VERIFIER, redirect_uri: CALLBACK,
      }.merge(overrides)
    end

    def refresh(token)
      post oauth_token_path, params: {
        client_id: OAuth::APPLICATION_CLIENT_ID, grant_type: "refresh_token", refresh_token: token,
      }
    end

    def bearer(token)
      { "Authorization" => "Bearer #{token}" }
    end

    def with_oauth_environment(values)
      previous = values.to_h { |key, _| [key, ENV[key]] }
      values.each { |key, value| ENV[key] = value }
      yield
    ensure
      previous.each { |key, value| ENV[key] = value }
    end
end
