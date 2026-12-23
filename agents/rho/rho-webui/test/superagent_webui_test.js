import { test, expect, beforeEach, afterEach } from "bun:test";
import { installDocument, flush } from "./support/dom.js";
import { t } from "../webui/kernel/i18n.js";
import { el } from "../webui/kernel/dom.js";
import { observable } from "../webui/kernel/observable.js";
import { createSlots } from "../webui/kernel/slots.js";
import { registerSuperagentWorkbenches } from "../webui/bundle/superagent.js";
import { questionForm } from "../webui/features/conversation/question_form.js";
import { openMemoryBindings } from "../webui/features/conversation/memory_bindings.js";

let restore;
beforeEach(() => { restore = installDocument(); });
afterEach(() => restore());

const settle = async () => {
  for (let i = 0; i < 10; i += 1) {
    await new Promise((resolve) => setTimeout(resolve, 5));
  }
  await flush();
};

function makeHarness(handlers = {}) {
  const controller = new AbortController();
  const requests = [];
  const navigations = [];
  const selected = [];
  const toasts = [];
  const workspaces = observable({ rows: [{ public_id: "ws-1", name: "Home" }], current: "ws-1" });
  const selection = observable({ id: null, workspace: "ws-1" });
  const convList = observable({ rows: [], loading: false });
  const inventory = observable({ plugins: [] });
  const navigation = observable("conversation");
  const slots = createSlots();
  let routerAddr = { panel: null, conversation: null, workspace: null, plugin: null, item: null };
  const routerListeners = new Set();

  const shell = {
    t,
    signal: controller.signal,
    requests,
    navigations,
    selected,
    toasts,
    slots,
    navigation,
    openPlugin: (id) => navigations.push(`plugin:${id}`),
    settings: { open: (section) => navigations.push(`settings:${section || "general"}`) },
    router: {
      read: () => ({ ...routerAddr }),
      push: (changes, opts = {}) => {
        routerAddr = { ...routerAddr, ...changes };
        if (opts.notify) for (const fn of routerListeners) fn(routerAddr);
      },
      subscribe: (fn) => {
        routerListeners.add(fn);
        return () => routerListeners.delete(fn);
      },
    },
    renderError: (err) => { throw err; },
    toast: (msg) => toasts.push(msg),
    navigate: (key) => {
      navigations.push(key);
      navigation.set(key);
    },
    workspaces: { state: workspaces, current: () => workspaces.get().current },
    inventory: { state: inventory, refresh: async () => {} },
    conversations: {
      selection,
      list: convList,
      select: (id, opts) => selected.push([id, opts]),
      startNew: () => selected.push([null, {}]),
      refreshList: async () => {},
    },
    call: async (path, options = {}) => {
      const method = options.method || "GET";
      const route = path.split("?")[0];
      requests.push({ method, path, route, body: options.body });
      const fn = handlers[`${method} ${route}`];
      if (!fn) throw new Error(`Unhandled ${method} ${path}`);
      return fn(options.body, path);
    },
  };

  const ui = { slots };
  registerSuperagentWorkbenches(ui, shell, {
    questionForm,
    botsPageFactory: () => ({ element: el("div", { class: "peers-slot-stub", text: "Scoped Peers Directory" }) }),
  });

  const mountMain = (key) => {
    const entry = slots.entries("main").find((e) => e.cell === key);
    if (!entry) throw new Error(`Missing main slot ${key}`);
    const instance = entry.component({ visible: true });
    document.body.append(instance.element);
    return instance;
  };

  return {
    shell,
    slots,
    mountMain,
    dispose: () => controller.abort(),
  };
}

test("Primary sidebar navigation renders 4 Superagent items with live counts and opens Personal Desk", async () => {
  const h = makeHarness({
    "GET /inbox": () => ({
      inbox: {
        counts: { needs_you: 3, running: 1, snoozed: 0, done: 0, skill_drafts: 2 },
        sections: { needs_you: [], running: [], snoozed: [], done: [] },
      },
    }),
    "POST /personal_desk": () => ({ conversation: { public_id: "desk-main", workspace_public_id: "ws-1" } }),
  });

  const navEntry = h.slots.entries("sidebar.panellist").find((e) => e.cell === "superagent-primary");
  expect(navEntry).toBeDefined();
  const nav = navEntry.component({ current: "conversation", collapsed: false });
  document.body.append(nav.element);
  await settle();

  const labels = [...nav.element.querySelectorAll("a")].map((a) => a.getAttribute("aria-label"));
  expect(labels).toEqual(["Personal Desk", "Inbox", "Routines", "Knowledge"]);
  expect(nav.element.textContent).toContain("3");
  expect(nav.element.textContent).toContain("2");

  const deskLink = nav.element.querySelector('a[aria-label="Personal Desk"]');
  deskLink.dispatchEvent(new Event("click", { button: 0 }));
  await settle();

  expect(h.shell.selected).toEqual([["desk-main", { workspace: "ws-1" }]]);
  nav.dispose();
  h.dispose();
});

test("Master-Detail Inbox workbench previews context, approves held tool calls inline, and marks tasks done", async () => {
  let completed = false;
  let approved = false;
  const h = makeHarness({
    "GET /inbox": () => ({
      inbox: {
        counts: { needs_you: completed ? 0 : 1, running: 1, snoozed: 0, done: completed ? 1 : 0, skill_drafts: 1 },
        sections: {
          needs_you: completed
            ? []
            : [{ public_id: "c-1", workspace_public_id: "ws-1", title: "Review Q4 numbers", reason: "approval_required", run_status: "running", run_public_id: "run-1" }],
          running: [{ public_id: "c-2", workspace_public_id: "ws-1", title: "Standing PR watch", reason: "automation_enabled" }],
          snoozed: [],
          done: completed ? [{ public_id: "c-1", workspace_public_id: "ws-1", title: "Review Q4 numbers", reason: "ready" }] : [],
        },
      },
    }),
    "GET /asks": () => ({
      asks: approved
        ? []
        : [{ run_public_id: "run-1", workspace_public_id: "ws-1", task_key: "t-approve", kind: "approval", tool_name: "web_fetch",
          tool_input: { url: "https://example.org/report" }, target: { kind: "runner", executor_public_id: "runner-1" },
          effect_profile: { kind: "read", effect_scope: "open" } }],
    }),
    "GET /conversations/history": () => ({
      turns: [{ public_id: "turn-1", position: 1, role: "assistant", content: "Prepared Q4 variance summary." }],
    }),
    "POST /runs/approve": (body) => {
      expect(body.public_id).toBe("run-1");
      expect(body.task_key).toBe("t-approve");
      approved = true;
      return { ok: true };
    },
    "POST /inbox/done": (body) => {
      expect(body.public_id).toBe("c-1");
      completed = true;
      return { outcome: "archived", conversation_public_id: "c-1" };
    },
  });

  const view = h.mountMain("inbox");
  await settle();

  expect(view.element.textContent).toContain("Review Q4 numbers");
  expect(view.element.textContent).toContain("Approval needed");
  expect(view.element.textContent).toContain("Prepared Q4 variance summary.");
  expect(view.element.textContent).toContain("Run tool web_fetch?");
  expect(view.element.textContent).toContain("1 proposed skill drafted by rho");

  const approveBtn = [...view.element.querySelectorAll("button")].find((b) => b.textContent.trim() === "Approve");
  const details = [...approveBtn.closest(".sa-card").querySelectorAll("pre")].map((node) => JSON.parse(node.textContent));
  expect(details).toEqual([{ url: "https://example.org/report" }, { kind: "runner", executor_public_id: "runner-1" }, { kind: "read", effect_scope: "open" }]);
  approveBtn.click();
  await settle();
  expect(approved).toBe(true);

  const doneBtn = [...view.element.querySelectorAll("button")].find((b) => b.textContent.includes("Mark done"));
  doneBtn.click();
  await settle();
  expect(completed).toBe(true);

  view.dispose();
  h.dispose();
});

test("Inbox submits typed field answers and omits optional fields", async () => {
  let submitted;
  const h = makeHarness({
    "GET /inbox": () => ({ inbox: {
      counts: { needs_you: 1 }, sections: { needs_you: [
        { public_id: "c-1", workspace_public_id: "ws-1", title: "Estimate", reason: "awaiting_human", run_public_id: "run-1" },
      ], running: [], snoozed: [], done: [] },
    } }),
    "GET /asks": () => ({ asks: submitted ? [] : [{
      run_public_id: "run-1", task_key: "estimate", kind: "ask", prompt: "Confirm the estimate",
      fields: [{ name: "count", label: "Count", type: "integer", required: true },
        { name: "ready", label: "Ready", type: "boolean", required: true },
        { name: "note", label: "Note", type: "string" }],
    }] }),
    "GET /conversations/history": () => ({ turns: [] }),
    "POST /answer": (body) => { submitted = body; return {}; },
  });
  const view = h.mountMain("inbox");
  await settle();
  const form = view.element.querySelector("form.question-form");
  form.querySelector("input:not([type=checkbox])").value = "0";
  form.querySelector("select").value = "false";
  form.requestSubmit();
  await settle();
  expect(submitted).toEqual({
    public_id: "run-1", workspace_public_id: "ws-1", task_key: "estimate", answer: { count: 0, ready: false },
  });
  view.dispose();
  h.dispose();
});

test("Knowledge Studio renders Memory folder tree and approves Skill proposals", async () => {
  let drafts = [{ public_id: "d-1", revision: "reviewed", name: "weekly-brief", scope: "agent", description: "Weekly brief steps", content: "# Brief\nSummarize wins." }];
  const h = makeHarness({
    "GET /inbox": () => ({ inbox: { counts: { needs_you: 0, skill_drafts: drafts.length }, sections: { needs_you: [], running: [], snoozed: [], done: [] } } }),
    "POST /personal_desk": () => ({ conversation: { public_id: "desk-1", workspace_public_id: "ws-1" } }),
    "GET /conversations/memory": () => ({
      memory: [
        { path: "speaker/profile.md", bytesize: 128 },
        { path: "agent/attention-rules.md", bytesize: 64 },
      ],
    }),
    "POST /conversations/memory/read": (_body) => ({
      memory: { public_id: "m-1", path: "speaker/profile.md", content: "# Owner Profile\nPrefers concise Chinese summaries.", lock_version: 1, bytesize: 128 },
    }),
    "GET /skills": () => ({
      skills: {
        collections: { agent: { public_id: "col-a" } },
        agent: drafts.length === 0 ? [{ public_id: "s-1", name: "weekly-brief", scope: "agent", description: "Weekly brief steps", collection_public_id: "col-a", lock_version: 1 }] : [],
        workspace: [],
        project: [],
      },
    }),
    "GET /skills/drafts": () => ({ skill_drafts: [
      ...drafts,
      { public_id: "d-2", name: "private-digest", scope: "workspace", workspace_public_id: "ws-2" },
    ] }),
    "GET /skills/show": () => ({ memory: { content: "# Brief\nSummarize wins." } }),
    "POST /skills/drafts/approve": (body) => {
      expect(body.public_id).toBe("d-1");
      expect(body.revision).toBe("reviewed");
      drafts = [];
      return { memory: { path: "skills/weekly-brief" }, approved_draft_public_id: "d-1" };
    },
  });

  const view = h.mountMain("knowledge");
  await settle();

  expect(view.element.textContent).toContain("speaker/");
  expect(view.element.textContent).toContain("profile.md");
  expect(view.element.textContent).toContain("Owner Profile");

  const skillsTab = [...view.element.querySelectorAll("button")].find((b) => b.textContent.includes("Skills"));
  skillsTab.click();
  await settle();

  expect(view.element.textContent).toContain("/weekly-brief");
  expect(view.element.textContent).not.toContain("private-digest");
  const approveBtn = [...view.element.querySelectorAll("button")].find((b) => b.textContent.includes("Approve"));
  approveBtn.click();
  await settle();

  expect(drafts).toHaveLength(0);
  expect(view.element.textContent).toContain("Summarize wins.");

  view.dispose();
  h.dispose();
});

test("Routines, Channels & Peers SlotHost bridge, and memory_bindings index mode work cleanly", async () => {
  const h = makeHarness({
    "GET /inbox": () => ({ inbox: { counts: { needs_you: 0, skill_drafts: 0 }, sections: { needs_you: [], running: [], snoozed: [], done: [] } } }),
    "GET /routines": () => ({
      routines: [{ kind: "event", public_id: "er-1", name: "CI Triage", what: "Inspect failure", starts: { source_key: "github", pattern: "failed" }, does: "check_in", status: "observe", enabled: true }],
      attention_policy: { quiet_hours: { enabled: true, start: "22:00", end: "08:00" }, daily_proactive_limit: 5 },
      observations: [{ source_key: "github", thread_key: "pr-1", decision: "would_accept", excerpt: "Build failed" }],
    }),
    "GET /channels": () => ({
      channels: {
        sources: [{ source_key: "github", name: "GitHub", kind: "webhook", enabled: true, target: "personal", accept_mode: "observe" }],
        attention_policy: {},
        observations: [],
        outbox_messages: [{ public_id: "ob-1", channel_key: "telegram:c1", thread_key: "42", purpose: "result", status: "sent", body: "Ready for review." }],
        active_adapters: ["telegram"],
      },
    }),
  });

  const routines = h.mountMain("routines");
  const channels = h.mountMain("channels");
  await settle();

  expect(routines.element.textContent).toContain("CI Triage");
  expect(routines.element.textContent).toContain("Quiet 22:00–08:00");
  expect(channels.element.textContent).toContain("Ready for review.");

  const peersTab = [...channels.element.querySelectorAll("button")].find((b) => b.textContent.includes("Scoped Peers"));
  peersTab.click();
  await settle();
  expect(channels.element.textContent).toContain("Scoped Peers Directory");

  routines.dispose();
  channels.dispose();
  h.dispose();

  const savedSelections = [];
  const dialog = openMemoryBindings({
    id: "conv-idx",
    writable: true,
    editor: {
      read: async () => ({
        memory_context: { mode: "index", bindings: [{ name: "workspace", source: { scope: "workspace" }, access: "read_write" }] },
        effective_memory_context: { bindings: [{ name: "workspace", scope: "workspace", access: "read_write", state: "active", collection_public_id: "col-w" }] },
      }),
      collections: async () => ({ memory_collections: [], pagination: { next_after: null } }),
      save: async (sel) => savedSelections.push(sel),
    },
  });
  await settle();

  dialog.element.querySelector("form").requestSubmit();
  await settle();

  expect(savedSelections).toEqual([{ mode: "index", bindings: [{ name: "workspace", source: { scope: "workspace" }, access: "read_write" }] }]);
  dialog.dispose();
});
