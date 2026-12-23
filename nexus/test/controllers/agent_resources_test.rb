require "test_helper"

class AgentResourcesTest < ActionDispatch::IntegrationTest
  setup do
    @owner = users(:member)
    sign_in_as @owner
    @connection = connect_agent_session(steward: @owner, agent_identifier: "console.resources", display_name: "My application")
    @agent = @connection.access_token.user
    @named = Users::DeclareNamedAgent.call(caller: @agent, name: "reviewer", scope: "steward",
      description: "Review changes", configuration: { prompt_mechanism: "default", approval_mode: "bypass",
        tool_definitions: [], approval_rules: nil, prompt_template: nil, compaction_policy: nil, default_model: nil,
        kernel_tools: ["nexus.memory.read"] }).user
  end

  test "detail offers declaration and scoped work without inventing named credentials" do
    get agent_path(@named)

    assert_response :success
    assert_select "a[href=?]", agent_configuration_path(@named), text: "Agent configuration"
    assert_select "details", text: /Saved configuration/ do
      assert_select "summary", text: "Saved configuration"
      assert_select "dd", text: "Allow without asking"
    end
    assert_select "a[href^='/conversations/new']", count: 0
    assert_select "a[href=?]", agent_work_report_path(@named)
    assert_select "[data-address-id]", count: 0
    assert_select "[data-application-executor-id=?]", @connection.executor_access_token.executor.public_id do
      assert_select "dd", text: "My application"
      assert_select "dd", text: "Ready"
    end
    assert_select "p", text: "No application connected", count: 0
    assert_select "body", text: /This Agent shares its application's connection and API keys/
    assert_select "a[href=?]", agent_api_keys_path(@named), count: 0
  end

  test "configuration is directly readable and escapes the Agent's own prompt text" do
    @named.update!(default_model: "retired/unavailable", memory_context_limit: { "bindings" => [
      { "name" => "conversation", "source" => { "scope" => "conversation" }, "access" => "read" },
    ] })
    @named.with_lock do
      PromptDocuments::Write.call(anchor: { user: @named }, slot: "system_prompt", content: "<script>own prompt</script>")
    end
    @agent.with_lock do
      PromptDocuments::Write.call(anchor: { user: @agent }, slot: "system_prompt", content: "Parent private prompt")
    end

    get agent_configuration_path(@named)

    assert_response :success
    assert_select "h1", text: "Agent configuration"
    assert_select "form[action=?]", agent_configuration_path(@named) do
      assert_select "select[name='configuration[approval_mode]'] option[selected][value=bypass]", text: "Allow without asking"
      assert_select "input[type=submit][value='Save tool approval']"
    end
    assert_select "section[aria-labelledby=agent-models-heading] dd", text: "retired/unavailable"
    assert_select "section[aria-labelledby=agent-tools-heading] dt", text: "Tool sources"
    assert_select "section[aria-labelledby=agent-access-heading] dd", text: "conversation: read only"
    assert_select "section[aria-labelledby=agent-instructions-heading]" do
      assert_select "h2", text: "Saved instructions"
      assert_select "dd", text: "Nexus defaults"
      assert_select "details[data-prompt-slot=system_prompt]:not([open]) pre", text: "<script>own prompt</script>"
    end
    assert_select "details:not([open]) > summary", text: "Technical configuration"
    assert_select "script", text: "own prompt", count: 0
    assert_not_includes response.body, "Parent private prompt"
  end

  test "a steward can change tool approval without replacing the rest of the declaration" do
    @named.with_lock do
      PromptDocuments::Write.call(anchor: { user: @named }, slot: "system_prompt", content: "Review with care")
    end
    declaration = AgentAPI::ProfilePresenter.configuration(@named)
    prompt = @named.prompt_documents.find_by!(slot: "system_prompt")

    patch agent_configuration_path(@named), params: {
      configuration: { approval_mode: "rules", prompt_mechanism: "raw" },
    }

    assert_response :see_other
    assert_redirected_to agent_configuration_path(@named)
    assert_equal declaration.merge(approval_mode: "rules"), AgentAPI::ProfilePresenter.configuration(@named.reload)
    assert_equal "Review with care", prompt.reload.content
    assert_nil @agent.reload.approval_mode
  end

  test "invalid approval modes are reported beside the field without changing the saved mode" do
    ["unknown", ""].each do |mode|
      patch agent_configuration_path(@named), params: { configuration: { approval_mode: mode } }

      assert_response :unprocessable_entity
      assert_select "select[aria-invalid=true] option[selected][value=bypass]"
      assert_select "#configuration_approval_mode_errors .field-error"
      assert_equal "bypass", @named.reload.approval_mode
    end
  end

  test "a tool-less Agent can clear its saved approval mode" do
    @agent.update!(approval_mode: "ask")

    patch agent_configuration_path(@agent), params: { configuration: { approval_mode: "" } }

    assert_redirected_to agent_configuration_path(@agent)
    assert_nil @agent.reload.approval_mode
  end

  test "removed Agents keep their saved mode visible and refuse changes" do
    @named.remove

    get agent_configuration_path(@named)
    assert_response :success
    assert_select "dd", text: "Allow without asking"
    assert_select "form[action=?]", agent_configuration_path(@named), count: 0

    patch agent_configuration_path(@named), params: { configuration: { approval_mode: "ask" } }
    assert_response :forbidden
    assert_equal "bypass", @named.reload.approval_mode
  end

  test "Agent directory finds removed Agents by handle and stays within the manager's Agents" do
    @named.update!(handle: "reviewer-renamed")
    @named.remove

    get agents_path, params: { query: "@REVIEWER-RENAMED", status: "removed" }

    assert_response :success
    assert_select "[data-agent-id]", count: 1
    assert_select "[data-agent-id=?]", @named.public_id
    assert_select "a[href=?]", agent_path(@named), text: @named.display_name
    assert_select "a[href=?]", agent_configuration_path(@named), text: "Agent configuration"
    assert_select "input[name=query][value='@REVIEWER-RENAMED'][maxlength='100']"
    assert_select "select[name=status] option[selected][value=removed]"

    get agent_path(@named)
    assert_select "form[action=?]", agent_restoration_path(@named)

    get agents_path, params: { query: users(:agent).display_name }
    assert_select "[data-agent-id=?]", users(:agent).public_id, count: 0

    get agents_path, params: { query: "reviewer-renamed", status: "active" }
    assert_select "[data-agent-id]", count: 0
    assert_select "body", text: /No matching Agents/
  end

  test "Agent search escapes wildcards and pagination retains filters" do
    @agent.update!(display_name: "Match_100%")
    @named.update!(display_name: "MatchZ100more")
    get agents_path, params: { query: "_100%" }
    assert_select "[data-agent-id]", count: 1
    assert_select "[data-agent-id=?]", @agent.public_id

    11.times do |index|
      create_agent_member(steward: @owner, agent_identifier: "directory-#{index}", display_name: "Directory #{index}")
    end
    get agents_path, params: { query: "Directory", status: "active" }
    assert_select "[data-agent-id]", count: 10
    assert_select "nav a[href*='page=2'][href*='query=Directory'][href*='status=active']"
    get agents_path, params: { query: "Directory", status: "active", page: 2 }
    assert_select "[data-agent-id]", count: 1
  end

  test "a non-steward administrator cannot read or update configuration" do
    sign_out
    sign_in_as users(:owner)

    get agent_configuration_path(@named)
    assert_response :not_found

    patch agent_configuration_path(@named), params: { configuration: { approval_mode: "ask" } }
    assert_response :not_found
    assert_equal "bypass", @named.reload.approval_mode
  end
end
