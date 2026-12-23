require "application_system_test_case"
require "net/http"
require "zlib"
require_relative "../test_helpers/runs_result_delivery_test_helper"

class WorkConsoleJourneyTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper
  include RunsResultDeliveryTestHelper

  test "a human follows application work through a question, result and diagnostic download" do
    @conversation.update!(title: "Quarterly review")
    _turn, run = open_turn!("Review the draft")
    call_round!(run, "r1", "ask", { prompt: "Which version should I review?" })
    question = run.tasks.where(type: Tasks::AwaitTask.sti_name).sole
    assert_equal "awaiting_input", question.status

    sign_in_directly(@human)
    visit root_url
    attention = find("main section[aria-label='Needs attention']")
    recent = find("section[aria-labelledby='recent-work-heading']")
    within(attention) { assert_link "View all attention tasks", href: attention_path }
    assert_operator attention.evaluate_script("this.getBoundingClientRect().bottom"), :<=,
      recent.evaluate_script("this.getBoundingClientRect().top")
    page.save_screenshot(Rails.root.join("tmp/screenshots/work-console-dashboard-desktop.png"))
    within("section[aria-labelledby='recent-work-heading']") { click_link "Quarterly review" }
    assert_current_path conversation_path(@conversation, return_to: "/")
    assert_text "Review the draft"
    back = find("main nav[aria-label='Back']").find_link("Back", href: root_path)
    breadcrumb = find("main nav[aria-label='Breadcrumb']").find_link(@workspace.name, href: workspace_path(@workspace))
    assert_operator back.evaluate_script("this.getBoundingClientRect().bottom"), :>,
      breadcrumb.evaluate_script("this.getBoundingClientRect().top")
    assert_operator breadcrumb.evaluate_script("this.getBoundingClientRect().bottom"), :>,
      back.evaluate_script("this.getBoundingClientRect().top")
    within("main") { click_link "Current execution" }
    assert_text run.public_id
    trace = find("section[aria-label='Execution trace']")
    assert_operator find("turbo-frame#task_inspector").evaluate_script("this.getBoundingClientRect().right"), :<=,
      trace.evaluate_script("this.getBoundingClientRect().left")
    within(trace) { click_link question.node_key }
    within("turbo-frame#task_inspector") do
      assert_text "Which version should I review?"
      assert_field "Your answer"
    end
    within("main nav", text: "Transcript") { click_link "Graph", exact: true }
    assert_selector "svg[aria-labelledby='run-graph-title'] a", count: run.tasks.count
    page.save_screenshot(Rails.root.join("tmp/screenshots/work-console-graph-desktop.png"))
    within("main nav", text: "Transcript") { click_link "Tasks", exact: true }
    # The graph already links this Task; scope the click to the loaded list.
    assert_current_path run_tasks_path(run), ignore_query: true
    within("table") { click_link question.node_key, exact: true }
    assert_current_path run_task_path(run, question.node_key), ignore_query: true
    assert_text "Which version should I review?"
    assert_text "Live updates connected"
    page.save_screenshot(Rails.root.join("tmp/screenshots/work-console-task-desktop.png"))
    fill_in "Your answer", with: "Version blue"
    click_button "Send answer"
    assert_text "Command accepted"
    assert_no_field "Your answer"
    assert_equal "completed", question.reload.status
    assert_equal "Version blue", question.content_bodies.find_by!(role: "output").effective_text

    schedule_loop!(run)
    run_round!(run, "r2", "Version blue is ready for review.")
    converge!
    within("main nav", text: "Transcript") { click_link "Conversation", exact: true }
    assert_text "Version blue is ready for review."
    page.save_screenshot(Rails.root.join("tmp/screenshots/work-console-conversation-desktop.png"))
    diagnostics = find("section[aria-labelledby='work-diagnostics-heading']")
    history = find("section[aria-labelledby='conversation-history-heading']")
    usage = find("aside[aria-labelledby='conversation-usage-heading']")
    assert_operator history.evaluate_script("this.getBoundingClientRect().right"), :<=,
      usage.evaluate_script("this.getBoundingClientRect().left")
    [history, usage].each do |section|
      assert_operator section.evaluate_script("this.getBoundingClientRect().bottom"), :<=,
        diagnostics.evaluate_script("this.getBoundingClientRect().top")
    end
    assert_equal @conversation.public_id, diagnostics.find("code").text
    download = diagnostics.find_link("Download diagnostics", href: conversation_export_path(@conversation))
    response = download_with_browser_session(download[:href])
    assert_equal "200", response.code
    assert_equal "application/gzip", response.content_type
    assert_includes response["content-disposition"], @conversation.public_id
    lines = Zlib::GzipReader.new(StringIO.new(response.body)).each_line.map { |line| JSON.parse(line) }
    assert lines.any? { |line| line.to_json.include?(run.public_id) }
    assert lines.any? { |line| line.to_json.include?("Version blue is ready for review.") }
  end

  private

    def download_with_browser_session(href)
      uri = URI.join(page.current_url, href)
      request = Net::HTTP::Get.new(uri)
      request["Cookie"] = page.driver.browser.manage.all_cookies.map { |cookie| "#{cookie.fetch(:name)}=#{cookie.fetch(:value)}" }.join("; ")
      Net::HTTP.start(uri.host, uri.port) { |http| http.request(request) }
    end
end

class MobileWorkConsoleJourneyTest < MobileSystemTestCase
  include ActiveJob::TestHelper
  include RunsResultDeliveryTestHelper

  test "long Mermaid source wraps inside its disclosure on a phone" do
    node_key = "graph-#{"n" * 58}"
    run = seed(model(node_key))
    sign_in_directly(@human)
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, mobile: true, deviceScaleFactor: 1)
    visit run_graph_path(run)

    click_link "Task dependencies"
    assert_focused "#run-graph-dependencies", "task dependencies should receive focus"
    within("#run-graph-dependencies") { assert_link node_key }
    find("summary", text: "Mermaid source for this page", exact_text: true).send_keys(:enter)
    source = find("details[open] pre", text: node_key)
    assert_includes source.find("code").text, "flowchart TD"
    assert source.evaluate_script("this.scrollWidth <= this.clientWidth + 1")
    assert_viewport_contains_page
  end

  test "long workspace names wrap in conversation and run headers in Chinese" do
    @workspace.update!(name: "运营工作区 · " + "BuildReadiness" * 4)
    _turn, run = open_turn!("Review release readiness")
    sign_in_directly(@human)
    browser = page.driver.browser
    browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, mobile: true, deviceScaleFactor: 1)
    browser.manage.add_cookie(name: "locale", value: "zh-CN")

    [conversation_path(@conversation), run_path(run)].each do |path|
      visit path
      assert_selector "html[lang='zh-CN']"
      assert_selector "main header", text: @workspace.name
      assert_equal 390, page.evaluate_script("document.documentElement.clientWidth")
      assert_viewport_contains_page
    end
  end

  test "narrow work navigation keeps a standalone task and its controls reachable" do
    run = seed(model("round1", "tools" => [Nexus::Tools::ASK]))
    start = Runs::Start.call(Runs::Start::Command.new(run: run, acting_user: @human))
    assert_predicate start, :accepted?
    schedule_loop!(run)
    call_round!(run, "round1", "ask", { prompt: "Confirm the standalone check" })
    question = run.tasks.where(type: Tasks::AwaitTask.sti_name).sole

    sign_in_directly(@human)
    visit root_url
    assert_text "Overview"
    attention = find("main section[aria-label='Needs attention']")
    recent = find("#recent-work-heading")
    assert_operator attention.evaluate_script("this.getBoundingClientRect().bottom"), :<=,
      recent.evaluate_script("this.getBoundingClientRect().top")
    assert_viewport_contains_page
    page.save_screenshot(Rails.root.join("tmp/screenshots/work-console-dashboard-mobile.png"))
    task_title = question.tool_name.presence || question.node_key
    within(attention) { assert_link task_title, exact: true }
    open_mobile_sidebar
    within("aside") { click_link "Needs attention", exact: true }
    assert_current_path attention_path
    within("article[data-run-id='#{run.public_id}']") do
      assert_text "Confirm the standalone check"
      click_link task_title, exact: true
    end
    assert_current_path run_task_path(run, question.node_key), ignore_query: true
    assert_text "Confirm the standalone check"
    assert_text "Live updates connected"
    assert_no_link "Conversation", exact: true
    within("section[aria-labelledby='work-diagnostics-heading']") do
      assert_text run.public_id
      assert_link "Download diagnostics", href: run_export_path(run)
    end
    assert_viewport_contains_page
    page.save_screenshot(Rails.root.join("tmp/screenshots/work-console-task-mobile.png"))
    fill_in "Your answer", with: "Proceed"
    click_button "Send answer"
    assert_text "Command accepted"
    assert_equal "completed", question.reload.status
    click_button "Pause", exact: true
    assert_button "Resume", exact: true
    click_button "Resume", exact: true
    assert_button "Pause", exact: true
    confirm_through_dialog { click_button "Stop", exact: true }
    assert_no_button "Pause", exact: true
    assert_predicate run.reload, :stopped?
    assert_viewport_contains_page
    within("main") { click_link "Back to work" }
    assert_current_path attention_path
    assert_no_selector "article[data-run-id='#{run.public_id}']"
  end

  test "overview and attention distinguish repeated tool approvals on a narrow screen" do
    keys = ["project", "notes-#{"n" * 58}"]
    calls = keys.map { |key| tool(key, "read_file", "input" => { "path" => "#{key}.md" }) }
    run = seed(parallel(*calls), model("summarize"), approval_mode: "ask",
      approval_rules: [{ "tool" => "read_file", "verdict" => "ask", "origin" => "author" }])
    Runs::Start.call(Runs::Start::Command.new(run: run, acting_user: @human))
    Runs::ScheduleReady.call(run_id: run.id)

    sign_in_directly(@human)
    browser = page.driver.browser
    browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, mobile: true, deviceScaleFactor: 1)
    browser.manage.add_cookie(name: "locale", value: "zh-CN")
    [root_path, workspace_path(@workspace), attention_path].each do |path|
      visit path
      assert_selector "html[lang='zh-CN']"
      keys.each do |key|
        within("article[data-task-key='#{key}']") do
          link = find_link("read_file", href: run_task_path(run, key, return_to: path), exact: true)
          assert_selector "[id='#{link["aria-describedby"]}']", exact_text: key
        end
      end
      assert_viewport_contains_page
    end
  end

  test "a member can approve a held tool from the mobile attention queue" do
    run = seed(tool("review", "read_file"), approval_mode: "ask",
      approval_rules: [{ "tool" => "read_file", "verdict" => "ask", "origin" => "author" }])
    Runs::Start.call(Runs::Start::Command.new(run: run, acting_user: @human))
    Runs::ScheduleReady.call(run_id: run.id)
    task = run.tasks.sole

    sign_in_directly(@human)
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, mobile: true, deviceScaleFactor: 1)
    visit attention_path
    within("article[data-run-id='#{run.public_id}']") { click_link "read_file", exact: true }
    approve = find("turbo-frame#task_inspector").find_button("Approve", exact: true)
    trace = find("section[aria-label='Execution trace']")
    assert_operator approve.evaluate_script("this.getBoundingClientRect().bottom"), :<=,
      trace.evaluate_script("this.getBoundingClientRect().top")
    assert_viewport_contains_page
    page.save_screenshot(Rails.root.join("tmp/screenshots/work-console-approval-mobile-390.png"))
    approve.click
    assert_text "Command accepted"
    assert_equal @human.id, task.reload.approved_by_user_id
  end

  test "a failed model task keeps its attempt and trace near the top on a phone" do
    prompt = "#{"Background for the model call. " * 280}End of the recorded input."
    run = seed(model("review", "prompt" => prompt))
    result = Runs::Start.call(Runs::Start::Command.new(run: run, acting_user: @human))
    assert_predicate result, :accepted?
    schedule_loop!(run)
    apply_via(attempt_for(run, "review"), sse_refused("The fixture could not complete the review."))
    Runs::ConvergeTerminalSteps.call
    task = loop_node(run, "review")
    assert_equal "failed", task.status

    sign_in_directly(@human)
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, mobile: true, deviceScaleFactor: 1)
    visit run_path(run)
    assert_button "Refresh", exact: true
    trace_link = find_link("Execution trace", href: "#run-execution-trace")
    assert_operator trace_link.evaluate_script("this.getBoundingClientRect().bottom"), :<=,
      page.evaluate_script("window.innerHeight")
    trace_link.click
    within("#run-execution-trace") { click_link task.node_key }
    assert_current_path run_task_path(run, task.node_key), ignore_query: true

    assert_selector "turbo-frame#task_inspector [role='alert']", text: /Failure/
    assert_no_text "End of the recorded input."
    attempt = find("h3", text: "Latest recorded model attempt", exact_text: true)
    trace_link = find_link("Execution trace", href: "#run-execution-trace")
    viewport_height = page.evaluate_script("window.innerHeight")
    [trace_link, attempt].each do |element|
      assert_operator element.evaluate_script("this.getBoundingClientRect().bottom"), :<=, viewport_height
    end
    page.save_screenshot(Rails.root.join("tmp/screenshots/work-console-failed-task-mobile-390.png"))

    trace_link.click
    assert_focused "#run-execution-trace", "execution trace should receive focus"
    within("#run-execution-trace") { assert_link task.node_key }
    find("summary", text: "Input", exact_text: true).click
    assert_text "End of the recorded input."
    assert_viewport_contains_page
  end

  private

    def assert_viewport_contains_page
      viewport = page.evaluate_script("document.documentElement.clientWidth")
      assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, viewport + 1
    end
end
