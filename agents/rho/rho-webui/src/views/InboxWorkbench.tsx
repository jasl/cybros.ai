import {
  AlertTriangle,
  ArrowUpRight,
  Check,
  CheckCircle2,
  Clock,
  Inbox as InboxIcon,
  Play,
  RefreshCw,
  Send,
  ShieldAlert,
  Sparkles,
  Wrench,
} from "lucide-react";
import { useCallback, useEffect, useMemo, useState } from "react";
import { openKnowledgeTab, openPersonalDesk } from "../bridge/actions";
import {
  notifySuperagentChanged,
  useKeyboardShortcut,
  useObservable,
  useRelativeTime,
} from "../bridge/hooks";
import { InboxStructuredQuestion } from "../components/InboxStructuredQuestion";
import { SimpleMarkdown } from "../components/SimpleMarkdown";
import {
  assertNever,
  type HeldAsk,
  type HistoryTurn,
  type InboxBucket,
  type InboxData,
  type InboxItem,
  type ShellBridge,
  type QuestionForm,
} from "../types";

type FilterTab = InboxBucket | "all";

function formatReason(reason: InboxItem["reason"], t: ShellBridge["t"]): { label: string; tone: "warn" | "danger" | "ok" | "neutral" } {
  switch (reason) {
    case "awaiting_human":
      return { label: t("inbox.answer_needed"), tone: "warn" };
    case "approval_required":
      return { label: t("inbox.approval_needed"), tone: "warn" };
    case "execution_failed":
      return { label: "Execution failed", tone: "danger" };
    case "working":
      return { label: "Running quietly", tone: "ok" };
    case "automation_enabled":
      return { label: "Standing routine", tone: "ok" };
    case "ready":
      return { label: "Ready for review", tone: "neutral" };
    default:
      return assertNever(reason);
  }
}

function buildSnoozeOptions(): Array<{ label: string; untilAt: string }> {
  const now = new Date();
  const inHours = (h: number) => new Date(now.getTime() + h * 3_600_000).toISOString();
  const tomorrow = new Date(now);
  tomorrow.setDate(tomorrow.getDate() + 1);
  tomorrow.setHours(9, 0, 0, 0);
  return [
    { label: "In 1 hour", untilAt: inHours(1) },
    { label: "Later today (+3h)", untilAt: inHours(3) },
    { label: "Tomorrow 09:00", untilAt: tomorrow.toISOString() },
    { label: "Someday (indefinite)", untilAt: "indefinite" },
  ];
}

function InboxRowCard({
  item,
  badge,
  selected,
  onSelect,
}: {
  item: InboxItem;
  badge: ReturnType<typeof formatReason>;
  selected: boolean;
  onSelect: () => void;
}) {
  const relTime = useRelativeTime(item.last_activity_at);
  const toneClasses =
    badge.tone === "warn"
      ? "bg-warn-soft text-warn-ink"
      : badge.tone === "danger"
        ? "bg-danger-soft text-danger"
        : badge.tone === "ok"
          ? "bg-ok-soft text-ok"
          : "bg-module text-ink-2";

  return (
    <button
      type="button"
      onClick={onSelect}
      className={`group flex w-full flex-col gap-1.5 rounded-xl border p-3 text-left transition-all ${
        selected
          ? "border-brand bg-brand-soft/35 shadow-xs"
          : "border-line bg-surface hover:border-stroke hover:bg-nav-hover/50"
      }`}
    >
      <div className="flex items-start justify-between gap-2">
        <div className="flex min-w-0 items-center gap-1.5">
          {badge.tone === "warn" ? (
            <span className="h-2 w-2 shrink-0 rounded-full bg-warn" />
          ) : badge.tone === "ok" ? (
            <span className="sa-live-dot h-2 w-2 shrink-0 rounded-full bg-ok" />
          ) : badge.tone === "danger" ? (
            <span className="h-2 w-2 shrink-0 rounded-full bg-danger" />
          ) : null}
          <span className="truncate text-[13.5px] font-semibold text-ink">
            {item.title || "Untitled task"}
          </span>
        </div>
        {relTime ? <span className="shrink-0 text-[11px] text-ink-3">{relTime}</span> : null}
      </div>

      <div className="flex flex-wrap items-center gap-1.5">
        {item.is_personal_desk ? (
          <span className="inline-flex items-center gap-1 rounded-full bg-brand-soft px-2 py-0.5 text-[11px] font-medium text-brand">
            <Sparkles className="h-3 w-3" /> Personal Desk
          </span>
        ) : null}
        <span className={`inline-flex items-center rounded-full px-2 py-0.5 text-[11px] font-medium ${toneClasses}`}>
          {badge.label}
        </span>
        {item.snoozed_until ? (
          <span className="inline-flex items-center gap-1 rounded-full bg-module px-2 py-0.5 text-[11px] text-ink-3">
            <Clock className="h-3 w-3" />
            {item.snoozed_until === "indefinite" ? "Someday" : new Date(item.snoozed_until).toLocaleString()}
          </span>
        ) : null}
      </div>
    </button>
  );
}

export function InboxWorkbench({
  shell,
  questionForm,
  visible = true,
}: {
  shell: ShellBridge;
  questionForm: QuestionForm;
  visible?: boolean;
}) {
  const wsState = useObservable(shell.workspaces.state);
  const workspaceId = wsState.current;

  const [data, setData] = useState<InboxData | null>(null);
  const [asks, setAsks] = useState<HeldAsk[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [filter, setFilter] = useState<FilterTab>("needs_you");
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [snoozeOpen, setSnoozeOpen] = useState(false);

  const [turns, setTurns] = useState<HistoryTurn[]>([]);
  const [turnsLoading, setTurnsLoading] = useState(false);
  const [replyDraft, setReplyDraft] = useState("");
  const [askAnswerDraft, setAskAnswerDraft] = useState("");
  const [acting, setActing] = useState(false);

  const refresh = useCallback(async () => {
    if (!workspaceId) return;
    try {
      const [inboxRes, asksRes] = await Promise.all([
        shell.call<{ inbox: InboxData }>(`/inbox?workspace_public_id=${encodeURIComponent(workspaceId)}`),
        shell.call<{ asks?: HeldAsk[] }>("/asks").catch(() => ({ asks: [] })),
      ]);
      setData(inboxRes.inbox);
      setAsks(asksRes.asks || []);
      setError("");
      notifySuperagentChanged();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not load Inbox");
    } finally {
      setLoading(false);
    }
  }, [shell, workspaceId]);

  useEffect(() => {
    if (visible) {
      setLoading(true);
      refresh();
    }
  }, [refresh, visible]);

  // Auto-switch initial tab to "all" if needs_you is empty on first load so the user sees live context
  const [autoSelectedInitialTab, setAutoSelectedInitialTab] = useState(false);
  useEffect(() => {
    if (!autoSelectedInitialTab && data) {
      setAutoSelectedInitialTab(true);
      if ((data.sections.needs_you?.length ?? 0) === 0) {
        setFilter("all");
      }
    }
  }, [autoSelectedInitialTab, data]);

  const visibleItems = useMemo<InboxItem[]>(() => {
    if (!data) return [];
    const s = data.sections;
    if (filter === "all") {
      return [
        ...(s.needs_you || []).map((r) => ({ ...r, section: "needs_you" as const })),
        ...(s.running || []).map((r) => ({ ...r, section: "running" as const })),
        ...(s.snoozed || []).map((r) => ({ ...r, section: "snoozed" as const })),
        ...(s.done || []).map((r) => ({ ...r, section: "done" as const })),
      ];
    }
    return (s[filter] || []).map((r) => ({ ...r, section: filter }));
  }, [data, filter]);

  useEffect(() => {
    if (visibleItems.length === 0) {
      setSelectedId(null);
      return;
    }
    if (!selectedId || !visibleItems.some((item) => item.public_id === selectedId)) {
      setSelectedId(visibleItems[0].public_id);
    }
  }, [selectedId, visibleItems]);

  const selectedItem = useMemo(
    () => visibleItems.find((item) => item.public_id === selectedId) ?? null,
    [selectedId, visibleItems],
  );

  // Load selected conversation history preview & mark read
  useEffect(() => {
    if (!selectedItem || !workspaceId) {
      setTurns([]);
      return;
    }
    let cancelled = false;
    setTurnsLoading(true);
    setAskAnswerDraft("");
    shell
      .call<{ turns?: HistoryTurn[]; items?: HistoryTurn[] }>(
        `/conversations/history?public_id=${encodeURIComponent(selectedItem.public_id)}&workspace_public_id=${encodeURIComponent(workspaceId)}&limit=10`,
      )
      .then((res) => {
        if (cancelled) return;
        setTurns(res.turns || res.items || []);
      })
      .catch(() => {
        if (!cancelled) setTurns([]);
      })
      .finally(() => {
        if (!cancelled) setTurnsLoading(false);
      });

    return () => {
      cancelled = true;
    };
  }, [selectedItem, shell, workspaceId]);

  const heldForSelected = useMemo(() => {
    if (!selectedItem) return [];
    return asks.filter(
      (a) =>
        a.conversation_public_id === selectedItem.public_id ||
        a.host_public_id === selectedItem.public_id ||
        (selectedItem.run_public_id && a.run_public_id === selectedItem.run_public_id),
    );
  }, [asks, selectedItem]);

  const openFullThread = useCallback(
    (item: InboxItem) => {
      shell
        .call("/inbox/read", {
          method: "POST",
          body: {
            public_id: item.public_id,
            workspace_public_id: item.workspace_public_id,
            activity_at: item.last_activity_at,
          },
        })
        .catch(() => {});
      shell.conversations.select(item.public_id, { workspace: item.workspace_public_id });
      shell.navigate("conversation");
    },
    [shell],
  );

  const performInboxAction = useCallback(
    async (path: string, body: Record<string, unknown>, toastLabel: string) => {
      if (!workspaceId || acting) return;
      setActing(true);
      setSnoozeOpen(false);
      try {
        await shell.call(path, {
          method: "POST",
          body: { workspace_public_id: workspaceId, ...body },
        });
        shell.toast(toastLabel, { tone: "success" });
        await refresh();
      } catch (err) {
        setError(err instanceof Error ? err.message : "Inbox update failed");
      } finally {
        setActing(false);
      }
    },
    [acting, refresh, shell, workspaceId],
  );

  const respondToHeldAsk = useCallback(
    async (ask: HeldAsk, decision: "approve" | "deny" | "answer", body?: { content: string } | { answer: Record<string, unknown> }) => {
      if (!workspaceId || acting) return false;
      setActing(true);
      try {
        const path =
          decision === "approve"
            ? "/runs/approve"
            : decision === "deny"
              ? "/runs/deny"
              : "/answer";
        const payload: Record<string, unknown> = {
          public_id: ask.run_public_id,
          workspace_public_id: workspaceId,
          task_key: ask.task_key,
          ...body,
        };
        await shell.call(path, { method: "POST", body: payload });
        setAskAnswerDraft("");
        shell.toast(decision === "approve" ? "Approved" : decision === "deny" ? "Denied" : "Answer sent", {
          tone: "success",
        });
        await refresh();
        return true;
      } catch (err) {
        setError(err instanceof Error ? err.message : "Could not submit decision");
        return false;
      } finally {
        setActing(false);
      }
    },
    [acting, refresh, shell, workspaceId],
  );

  const sendQuickReply = useCallback(async () => {
    const text = replyDraft.trim();
    if (!text || !selectedItem || !workspaceId || acting) return;
    setActing(true);
    try {
      await shell
        .call("/followers/attach", {
          method: "POST",
          body: {
            public_id: selectedItem.public_id,
            workspace_public_id: workspaceId,
            host_type: "conversation",
          },
        })
        .catch(() => {});
      await shell.call("/say", {
        method: "POST",
        body: {
          public_id: selectedItem.public_id,
          workspace_public_id: workspaceId,
          text,
          wait: false,
        },
      });
      setReplyDraft("");
      shell.toast("Sent to thread", { tone: "success" });
      await refresh();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not send message");
    } finally {
      setActing(false);
    }
  }, [acting, refresh, replyDraft, selectedItem, shell, workspaceId]);

  useKeyboardShortcut(
    useCallback(
      (event: KeyboardEvent) => {
        if (!visible || visibleItems.length === 0) return;
        const idx = visibleItems.findIndex((item) => item.public_id === selectedId);
        if (event.key === "j" || event.key === "ArrowDown") {
          event.preventDefault();
          const next = visibleItems[(idx + 1) % visibleItems.length];
          if (next) setSelectedId(next.public_id);
        } else if (event.key === "k" || event.key === "ArrowUp") {
          event.preventDefault();
          const prev = visibleItems[(idx - 1 + visibleItems.length) % visibleItems.length];
          if (prev) setSelectedId(prev.public_id);
        } else if (event.key === "e" && selectedItem && selectedItem.section !== "done") {
          event.preventDefault();
          performInboxAction("/inbox/done", { public_id: selectedItem.public_id }, "Marked done");
        } else if (event.key === "Enter" && selectedItem) {
          event.preventDefault();
          openFullThread(selectedItem);
        }
      },
      [openFullThread, performInboxAction, selectedId, selectedItem, visible, visibleItems],
    ),
    visible,
  );

  const counts = data?.counts ?? { needs_you: 0, running: 0, snoozed: 0, done: 0, skill_drafts: 0 };
  const totalCount = counts.needs_you + counts.running + counts.snoozed + counts.done;

  const tabs: Array<{ key: FilterTab; label: string; count: number }> = [
    { key: "needs_you", label: "Needs you", count: counts.needs_you },
    { key: "running", label: "Running", count: counts.running },
    { key: "snoozed", label: "Snoozed", count: counts.snoozed },
    { key: "done", label: "Done", count: counts.done },
    { key: "all", label: "All", count: totalCount },
  ];

  return (
    <div className="sa-workbench sa-animate-in">
      {/* Top Studio Header */}
      <header className="flex flex-wrap items-center justify-between gap-3 border-b border-line px-6 py-4">
        <div>
          <div className="flex items-center gap-2.5">
            <h1 className="text-lg font-semibold tracking-tight text-ink">Inbox</h1>
            {counts.needs_you > 0 ? (
              <span className="rounded-full bg-warn-soft px-2.5 py-0.5 text-xs font-semibold text-warn-ink">
                {counts.needs_you} awaiting you
              </span>
            ) : (
              <span className="rounded-full bg-ok-soft px-2.5 py-0.5 text-xs font-medium text-ok">
                Inbox zero
              </span>
            )}
          </div>
          <p className="mt-0.5 text-xs text-ink-2">
            Sorted by whose turn it is. Background tasks run silently until a decision or deliverable is ready.
          </p>
        </div>

        <div className="flex items-center gap-2">
          <div className="hidden items-center gap-1.5 text-[11px] text-ink-3 xl:flex mr-2">
            <kbd className="sa-kbd">J</kbd>
            <kbd className="sa-kbd">K</kbd>
            <span>navigate</span>
            <kbd className="sa-kbd ml-1">E</kbd>
            <span>done</span>
            <kbd className="sa-kbd ml-1">↵</kbd>
            <span>open</span>
          </div>
          <button
            type="button"
            onClick={() => openPersonalDesk(shell)}
            className="inline-flex items-center gap-1.5 rounded-lg bg-brand px-3 py-1.5 text-xs font-medium text-brand-ink shadow-xs transition-opacity hover:opacity-90"
          >
            <Sparkles className="h-3.5 w-3.5" />
            Personal Desk
          </button>
          <button
            type="button"
            aria-label="Refresh"
            onClick={() => refresh()}
            className="rounded-lg border border-line bg-surface p-1.5 text-ink-2 transition-colors hover:bg-hover hover:text-ink"
          >
            <RefreshCw className="h-4 w-4" />
          </button>
        </div>
      </header>

      {error ? (
        <div role="alert" className="mx-6 mt-3 rounded-xl border border-danger/30 bg-danger-soft px-4 py-2.5 text-xs text-danger">
          {error}
        </div>
      ) : null}

      {/* Pending Skill Proposals Callout */}
      {counts.skill_drafts > 0 ? (
        <div className="mx-6 mt-3 flex flex-wrap items-center justify-between gap-3 rounded-xl border border-brand/30 bg-brand-soft/45 px-4 py-2.5">
          <div className="flex items-center gap-2.5 text-xs font-medium text-ink">
            <Wrench className="h-4 w-4 text-brand" />
            <span>
              <strong>{counts.skill_drafts}</strong> proposed skill{counts.skill_drafts === 1 ? "" : "s"} drafted by rho and waiting for your approval.
            </span>
          </div>
          <button
            type="button"
            onClick={() => openKnowledgeTab(shell, "skills")}
            className="inline-flex items-center gap-1 rounded-lg bg-surface px-3 py-1 text-xs font-medium text-ink shadow-xs border border-line hover:border-stroke"
          >
            Review proposals <ArrowUpRight className="h-3.5 w-3.5" />
          </button>
        </div>
      ) : null}

      {/* Filter Segmented Strip */}
      <div className="flex items-center gap-1 overflow-x-auto border-b border-line px-6 py-2.5">
        {tabs.map((tab) => {
          const active = filter === tab.key;
          return (
            <button
              key={tab.key}
              type="button"
              onClick={() => setFilter(tab.key)}
              className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-medium transition-colors ${
                active ? "bg-nav-active text-ink" : "text-ink-2 hover:bg-nav-hover hover:text-ink"
              }`}
            >
              <span>{tab.label}</span>
              <span
                className={`rounded-full px-1.5 py-0.2 text-[10.5px] ${
                  active ? "bg-surface text-ink" : "bg-module text-ink-3"
                }`}
              >
                {tab.count}
              </span>
            </button>
          );
        })}
      </div>

      {/* Master-Detail Body */}
      <div className="grid min-h-0 flex-1 grid-cols-1 lg:grid-cols-[360px_minmax(0,1fr)] xl:grid-cols-[400px_minmax(0,1fr)]">
        {/* Left Queue */}
        <div className="flex min-h-0 flex-col gap-2 overflow-y-auto border-b border-line p-4 lg:border-r lg:border-b-0">
          {loading && !data ? (
            <div className="py-12 text-center text-xs text-ink-3">Loading inbox…</div>
          ) : visibleItems.length === 0 ? (
            <div className="flex flex-col items-center justify-center rounded-2xl border border-dashed border-line px-6 py-14 text-center">
              <CheckCircle2 className="h-7 w-7 text-ok mb-2" />
              <div className="text-sm font-medium text-ink">
                {filter === "needs_you" ? "Nothing needs your attention" : `No items in ${filter}`}
              </div>
              <p className="mt-1 text-xs text-ink-3">
                Quiet routines and background tasks stay out of your way until they finish or hit a decision.
              </p>
            </div>
          ) : (
            visibleItems.map((item) => (
              <InboxRowCard
                key={item.public_id}
                item={item}
                badge={formatReason(item.reason, shell.t)}
                selected={item.public_id === selectedItem?.public_id}
                onSelect={() => setSelectedId(item.public_id)}
              />
            ))
          )}
        </div>

        {/* Right Triage Detail & Inline Action Deck */}
        <div className="flex min-h-0 flex-col bg-surface/40">
          {!selectedItem ? (
            <div className="flex flex-1 flex-col items-center justify-center p-8 text-center text-ink-3">
              <InboxIcon className="h-8 w-8 mb-2 opacity-50" />
              <div className="text-sm font-medium text-ink-2">Select a task to inspect</div>
              <div className="mt-1 text-xs">Preview deliverables, approve held actions or reply inline without leaving Inbox.</div>
            </div>
          ) : (
            <>
              {/* Inspector Action Toolbar */}
              <div className="flex flex-wrap items-center justify-between gap-3 border-b border-line bg-surface px-5 py-3.5">
                <div className="min-w-0">
                  <div className="flex items-center gap-2">
                    <h2 className="truncate text-sm font-semibold text-ink">
                      {selectedItem.title || "Untitled task"}
                    </h2>
                    {selectedItem.is_personal_desk ? (
                      <span className="rounded-full bg-brand-soft px-2 py-0.5 text-[10.5px] font-medium text-brand">
                        Personal Desk
                      </span>
                    ) : null}
                  </div>
                  <div className="mt-0.5 text-[11px] text-ink-3">
                    {formatReason(selectedItem.reason, shell.t).label} · ID {selectedItem.public_id.slice(0, 12)}
                  </div>
                </div>

                <div className="relative flex flex-wrap items-center gap-2">
                  {selectedItem.section === "snoozed" ? (
                    <button
                      type="button"
                      disabled={acting}
                      onClick={() =>
                        performInboxAction(
                          "/inbox/snooze",
                          { public_id: selectedItem.public_id, until_at: null },
                          "Woke task now",
                        )
                      }
                      className="inline-flex items-center gap-1.5 rounded-lg border border-line bg-surface px-2.5 py-1.5 text-xs font-medium text-ink hover:bg-hover"
                    >
                      <Play className="h-3.5 w-3.5" /> Wake now
                    </button>
                  ) : selectedItem.section !== "done" ? (
                    <div className="relative">
                      <button
                        type="button"
                        disabled={acting}
                        onClick={() => setSnoozeOpen((o) => !o)}
                        className="inline-flex items-center gap-1.5 rounded-lg border border-line bg-surface px-2.5 py-1.5 text-xs font-medium text-ink hover:bg-hover"
                      >
                        <Clock className="h-3.5 w-3.5 text-ink-2" /> Snooze
                      </button>
                      {snoozeOpen ? (
                        <div className="absolute right-0 z-20 mt-1.5 w-48 rounded-xl border border-stroke bg-surface p-1 shadow-lg">
                          {buildSnoozeOptions().map((opt) => (
                            <button
                              key={opt.label}
                              type="button"
                              onClick={() =>
                                performInboxAction(
                                  "/inbox/snooze",
                                  { public_id: selectedItem.public_id, until_at: opt.untilAt },
                                  `Snoozed (${opt.label})`,
                                )
                              }
                              className="flex w-full rounded-lg px-2.5 py-1.5 text-left text-xs text-ink hover:bg-nav-hover"
                            >
                              {opt.label}
                            </button>
                          ))}
                        </div>
                      ) : null}
                    </div>
                  ) : null}

                  {selectedItem.section !== "done" ? (
                    <button
                      type="button"
                      disabled={acting}
                      onClick={() =>
                        performInboxAction("/inbox/done", { public_id: selectedItem.public_id }, "Marked done")
                      }
                      className="inline-flex items-center gap-1.5 rounded-lg border border-line bg-surface px-2.5 py-1.5 text-xs font-medium text-ink hover:bg-hover"
                    >
                      <Check className="h-3.5 w-3.5 text-ok" /> Mark done
                    </button>
                  ) : null}

                  <button
                    type="button"
                    onClick={() => openFullThread(selectedItem)}
                    className="inline-flex items-center gap-1.5 rounded-lg bg-brand px-3 py-1.5 text-xs font-medium text-brand-ink hover:opacity-90"
                  >
                    Open full thread <ArrowUpRight className="h-3.5 w-3.5" />
                  </button>
                </div>
              </div>

              {/* Inline Held Approvals / Questions Deck */}
              {heldForSelected.length > 0 ? (
                <div className="space-y-2 border-b border-line bg-warn-soft/35 px-5 py-3.5">
                  {heldForSelected.map((ask) => {
                    const isApproval = ask.kind === "approval" || ask.kind === "tool_approval";
                    return (
                      <div key={`${ask.run_public_id}-${ask.task_key}`} className="sa-card p-3.5">
                        <div className="flex items-center gap-2 text-xs font-semibold text-warn-ink">
                          {isApproval ? (
                            <ShieldAlert className="h-4 w-4" />
                          ) : (
                            <AlertTriangle className="h-4 w-4" />
                          )}
                          <span>{isApproval ? "Tool approval required" : "Question from rho"}</span>
                        </div>
                        <p className="mt-1.5 text-xs text-ink whitespace-pre-wrap">
                          {ask.prompt || (ask.tool_name ? `Run tool ${ask.tool_name}?` : "Input requested")}
                        </p>
                        {isApproval && (
                          <dl className="mt-2 space-y-2 text-xs">
                            {([
                              [shell.t("task.input"), ask.tool_input],
                              [shell.t("task.target"), ask.target],
                              [shell.t("task.effect_profile"), ask.effect_profile],
                            ] as const).map(([label, value]) => value && (
                              <div key={label}>
                                <dt className="font-semibold">{label}</dt>
                                <dd><pre className="max-h-48 overflow-auto whitespace-pre-wrap wrap-anywhere">{JSON.stringify(value, null, 2)}</pre></dd>
                              </div>
                            ))}
                          </dl>
                        )}
                        {isApproval ? (
                          <div className="mt-3 flex items-center gap-2">
                            <button
                              type="button"
                              disabled={acting}
                              onClick={() => respondToHeldAsk(ask, "approve")}
                              className="rounded-lg bg-brand px-3 py-1.5 text-xs font-medium text-brand-ink hover:opacity-90"
                            >
                              Approve
                            </button>
                            <button
                              type="button"
                              disabled={acting}
                              onClick={() => respondToHeldAsk(ask, "deny")}
                              className="rounded-lg border border-line bg-surface px-3 py-1.5 text-xs font-medium text-ink hover:bg-hover"
                            >
                              Deny
                            </button>
                          </div>
                        ) : ask.fields?.length ? (
                          <InboxStructuredQuestion ask={ask} questionForm={questionForm} disabled={acting} onRespond={respondToHeldAsk} />
                        ) : (
                          <form
                            className="mt-2.5 flex items-center gap-2"
                            onSubmit={(e) => {
                              e.preventDefault();
                              if (askAnswerDraft.trim()) respondToHeldAsk(ask, "answer", { content: askAnswerDraft.trim() });
                            }}
                          >
                            <input
                              type="text"
                              value={askAnswerDraft}
                              onChange={(e) => setAskAnswerDraft(e.target.value)}
                              placeholder="Type your answer…"
                              className="min-w-0 flex-1 rounded-lg border border-line bg-surface px-3 py-1.5 text-xs text-ink focus:border-brand focus:outline-none"
                            />
                            <button
                              type="submit"
                              disabled={acting || !askAnswerDraft.trim()}
                              className="rounded-lg bg-brand px-3 py-1.5 text-xs font-medium text-brand-ink disabled:opacity-50"
                            >
                              Send answer
                            </button>
                          </form>
                        )}
                      </div>
                    );
                  })}
                </div>
              ) : null}

              {/* Transcript Preview */}
              <div className="min-h-0 flex-1 space-y-3 overflow-y-auto p-5">
                {turnsLoading ? (
                  <div className="py-8 text-center text-xs text-ink-3">Loading recent context…</div>
                ) : turns.length === 0 ? (
                  <div className="py-8 text-center text-xs text-ink-3">
                    No messages recorded yet. Send an instruction below or open the full thread.
                  </div>
                ) : (
                  turns.map((turn) => {
                    const body = turn.active_variant?.content ?? turn.content ?? turn.text ?? "";
                    const isUser = turn.role === "user";
                    return (
                      <div
                        key={turn.public_id}
                        className={`rounded-2xl px-4 py-3 ${
                          isUser
                            ? "ml-8 border border-brand/20 bg-brand-soft/35"
                            : "mr-4 border border-line bg-surface"
                        }`}
                      >
                        <div className="mb-1 flex items-center justify-between text-[11px] font-medium text-ink-3">
                          <span>{isUser ? "You" : "rho"}</span>
                          {turn.status && turn.status !== "completed" ? (
                            <span className="text-warn-ink">{turn.status}</span>
                          ) : null}
                        </div>
                        {body ? (
                          <SimpleMarkdown text={body} />
                        ) : (
                          <span className="italic text-xs text-ink-3">(working / tool execution)</span>
                        )}
                      </div>
                    );
                  })
                )}
              </div>

              {/* Inline Quick Reply / Steer Bar */}
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  sendQuickReply();
                }}
                className="flex items-center gap-2 border-t border-line bg-surface px-5 py-3"
              >
                <input
                  type="text"
                  value={replyDraft}
                  onChange={(e) => setReplyDraft(e.target.value)}
                  placeholder={`Reply or steer "${selectedItem.title || "task"}"…`}
                  className="min-w-0 flex-1 rounded-xl border border-line bg-module/60 px-3.5 py-2 text-xs text-ink placeholder:text-ink-3 focus:border-brand focus:bg-surface focus:outline-none"
                />
                <button
                  type="submit"
                  disabled={acting || !replyDraft.trim()}
                  className="inline-flex items-center gap-1.5 rounded-xl bg-brand px-3.5 py-2 text-xs font-medium text-brand-ink transition-opacity hover:opacity-90 disabled:opacity-45"
                >
                  <Send className="h-3.5 w-3.5" /> Send
                </button>
              </form>
            </>
          )}
        </div>
      </div>
    </div>
  );
}
