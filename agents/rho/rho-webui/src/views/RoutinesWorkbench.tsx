import {
  ArrowUpRight,
  BellOff,
  CalendarClock,
  Eye,
  Pause,
  Play,
  Plus,
  RefreshCw,
  Trash2,
  Zap,
} from "lucide-react";
import { useCallback, useEffect, useMemo, useState } from "react";
import { useObservable } from "../bridge/hooks";
import { Modal } from "../components/Modal";
import type {
  AttentionPolicy,
  ObservationRow,
  RoutineDoes,
  RoutineItem,
  RoutineKind,
  ShellBridge,
} from "../types";

type RoutineFilter = "all" | "time" | "event" | "check_in";

function formatRoutineStarts(row: RoutineItem): string {
  const s = row.starts || {};
  if (row.kind === "event") {
    const src = String(s.source_key || "*");
    const pat = s.pattern ? ` matching "${String(s.pattern)}"` : "";
    return `Event on ${src}${pat}`;
  }
  if (s.kind === "daily") {
    return `Daily at ${String(s.local_time || s.time_of_day || "09:00")} (${String(s.time_zone || s.timezone || "UTC")})`;
  }
  if (s.kind === "interval") {
    const secs = Number(s.every_seconds || 3600);
    return secs % 3600 === 0 ? `Every ${secs / 3600}h` : `Every ${secs}s`;
  }
  if (s.kind === "once") {
    return `Once at ${String(s.run_at || "")}`;
  }
  return "Scheduled";
}

export function RoutinesWorkbench({
  shell,
  visible = true,
}: {
  shell: ShellBridge;
  visible?: boolean;
}) {
  const wsState = useObservable(shell.workspaces.state);
  const workspaceId = wsState.current;

  const [routines, setRoutines] = useState<RoutineItem[]>([]);
  const [attention, setAttention] = useState<AttentionPolicy>({});
  const [observations, setObservations] = useState<ObservationRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [filter, setFilter] = useState<RoutineFilter>("all");

  const [createOpen, setCreateOpen] = useState(false);
  const [attentionOpen, setAttentionOpen] = useState(false);
  const [obsOpen, setObsOpen] = useState(false);

  // Create Routine Modal State
  const [kind, setKind] = useState<RoutineKind>("time");
  const [name, setName] = useState("");
  const [what, setWhat] = useState("");
  const [does, setDoes] = useState<RoutineDoes>("check_in");
  const [scheduleKind, setScheduleKind] = useState<"daily" | "interval">("daily");
  const [timeOfDay, setTimeOfDay] = useState("09:00");
  const [timezone, setTimezone] = useState(
    () => Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC",
  );
  const [everyHours, setEveryHours] = useState("4");
  const [sourceKey, setSourceKey] = useState("*");
  const [pattern, setPattern] = useState("");
  const [saving, setSaving] = useState(false);

  // Attention Policy Modal State
  const [quietEnabled, setQuietEnabled] = useState(false);
  const [quietStart, setQuietStart] = useState("23:00");
  const [quietEnd, setQuietEnd] = useState("08:00");
  const [quietTz, setQuietTz] = useState("UTC");
  const [dailyCap, setDailyCap] = useState("6");

  const refresh = useCallback(async () => {
    if (!workspaceId) return;
    try {
      const res = await shell.call<{
        routines: RoutineItem[];
        attention_policy?: AttentionPolicy;
        observations?: ObservationRow[];
      }>(`/routines?workspace_public_id=${encodeURIComponent(workspaceId)}`);
      setRoutines(res.routines || []);
      const policy = res.attention_policy || {};
      setAttention(policy);
      setObservations(res.observations || []);
      setQuietEnabled(Boolean(policy.quiet_hours?.enabled));
      setQuietStart(policy.quiet_hours?.start || "23:00");
      setQuietEnd(policy.quiet_hours?.end || "08:00");
      setQuietTz(
        policy.quiet_hours?.time_zone ||
          policy.quiet_hours?.timezone ||
          Intl.DateTimeFormat().resolvedOptions().timeZone ||
          "UTC",
      );
      setDailyCap(String(policy.daily_proactive_limit ?? 6));
      setError("");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not load routines");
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

  const filteredRoutines = useMemo(() => {
    return routines.filter((r) => {
      if (filter === "all") return true;
      if (filter === "check_in") return r.does === "check_in";
      return r.kind === filter;
    });
  }, [filter, routines]);

  const toggleRoutine = async (row: RoutineItem) => {
    if (!workspaceId) return;
    try {
      await shell.call("/routines/toggle", {
        method: "POST",
        body: {
          workspace_public_id: workspaceId,
          kind: row.kind,
          public_id: row.public_id,
          conversation_public_id: row.conversation_public_id,
          enabled: !row.enabled,
        },
      });
      shell.toast(!row.enabled ? "Routine resumed" : "Routine paused", { tone: "success" });
      await refresh();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not update routine");
    }
  };

  const removeRoutine = async (row: RoutineItem) => {
    if (!workspaceId) return;
    try {
      await shell.call("/routines/rm", {
        method: "POST",
        body: {
          workspace_public_id: workspaceId,
          kind: row.kind,
          public_id: row.public_id,
          conversation_public_id: row.conversation_public_id,
        },
      });
      shell.toast("Routine removed", { tone: "success" });
      await refresh();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not remove routine");
    }
  };

  const submitCreate = async () => {
    if (!workspaceId || !what.trim() || saving) return;
    setSaving(true);
    try {
      const body: Record<string, unknown> = {
        workspace_public_id: workspaceId,
        kind,
        name: name.trim() || undefined,
        what: what.trim(),
        does,
      };
      if (kind === "event") {
        body.source_key = sourceKey.trim() || "*";
        body.pattern = pattern.trim() || undefined;
      } else if (scheduleKind === "daily") {
        body.rule = { kind: "daily", local_time: timeOfDay.trim(), time_zone: timezone.trim() || "UTC" };
      } else {
        const hours = Math.max(1, Number(everyHours) || 4);
        body.rule = {
          kind: "interval",
          every_seconds: hours * 3600,
          starts_at: new Date(Date.now() + 60_000).toISOString(),
        };
      }
      await shell.call("/routines/create", { method: "POST", body });
      setCreateOpen(false);
      setName("");
      setWhat("");
      setPattern("");
      shell.toast("Routine saved", { tone: "success" });
      await refresh();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not create routine");
    } finally {
      setSaving(false);
    }
  };

  const saveAttention = async () => {
    setSaving(true);
    try {
      await shell.call("/channels/attention", {
        method: "PUT",
        body: {
          quiet_hours: quietEnabled
            ? { enabled: true, start: quietStart, end: quietEnd, time_zone: quietTz }
            : { enabled: false, start: quietStart, end: quietEnd, time_zone: quietTz },
          daily_proactive_limit: Math.min(100, Math.max(1, Number(dailyCap) || 6)),
        },
      });
      setAttentionOpen(false);
      shell.toast("Attention policy saved", { tone: "success" });
      await refresh();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not save attention policy");
    } finally {
      setSaving(false);
    }
  };

  const activeCount = routines.filter((r) => r.enabled).length;
  const checkInCount = routines.filter((r) => r.does === "check_in").length;

  return (
    <div className="sa-workbench sa-animate-in">
      <header className="flex flex-wrap items-center justify-between gap-3 border-b border-line px-6 py-4">
        <div>
          <div className="flex items-center gap-2.5">
            <h1 className="text-lg font-semibold tracking-tight text-ink">Routines</h1>
            <span className="rounded-full bg-module px-2.5 py-0.5 text-xs font-medium text-ink-2">
              {activeCount} active · {checkInCount} silent check-in{checkInCount === 1 ? "" : "s"}
            </span>
          </div>
          <p className="mt-0.5 text-xs text-ink-2">
            Work rho starts on a schedule or an external event. Silent check-ins only interrupt you when something material changes.
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            onClick={() => setAttentionOpen(true)}
            className="inline-flex items-center gap-1.5 rounded-lg border border-line bg-surface px-3 py-1.5 text-xs font-medium text-ink-2 transition-colors hover:border-stroke hover:text-ink"
          >
            <BellOff className="h-3.5 w-3.5 text-brand" />
            {attention.quiet_hours?.enabled
              ? `Quiet ${attention.quiet_hours.start}–${attention.quiet_hours.end}`
              : "Quiet hours off"}
            {" · "}Cap {attention.daily_proactive_limit ?? 6}/day
          </button>

          {observations.length > 0 ? (
            <button
              type="button"
              onClick={() => setObsOpen(true)}
              className="inline-flex items-center gap-1.5 rounded-lg border border-line bg-surface px-3 py-1.5 text-xs font-medium text-ink-2 hover:border-stroke hover:text-ink"
            >
              <Eye className="h-3.5 w-3.5" /> {observations.length} observed
            </button>
          ) : null}

          <button
            type="button"
            onClick={() => setCreateOpen(true)}
            className="inline-flex items-center gap-1.5 rounded-lg bg-brand px-3 py-1.5 text-xs font-medium text-brand-ink shadow-xs hover:opacity-90"
          >
            <Plus className="h-3.5 w-3.5" /> New routine
          </button>

          <button
            type="button"
            aria-label="Refresh"
            onClick={() => refresh()}
            className="rounded-lg border border-line bg-surface p-1.5 text-ink-2 hover:bg-hover hover:text-ink"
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

      {/* Filter Bar */}
      <div className="flex items-center gap-1 border-b border-line px-6 py-2.5">
        {(
          [
            ["all", "All routines"],
            ["time", "Scheduled"],
            ["event", "Event-triggered"],
            ["check_in", "Silent check-ins"],
          ] as const
        ).map(([key, label]) => (
          <button
            key={key}
            type="button"
            onClick={() => setFilter(key)}
            className={`rounded-lg px-3 py-1.5 text-xs font-medium transition-colors ${
              filter === key ? "bg-nav-active text-ink" : "text-ink-2 hover:bg-nav-hover hover:text-ink"
            }`}
          >
            {label}
          </button>
        ))}
      </div>

      {/* Cards Grid */}
      <div className="min-h-0 flex-1 overflow-y-auto p-6">
        {loading && routines.length === 0 ? (
          <div className="py-12 text-center text-xs text-ink-3">Loading routines…</div>
        ) : filteredRoutines.length === 0 ? (
          <div className="mx-auto max-w-md rounded-2xl border border-dashed border-line px-6 py-14 text-center">
            <CalendarClock className="mx-auto mb-2.5 h-8 w-8 text-ink-3" />
            <div className="text-sm font-semibold text-ink">No routines in this view</div>
            <p className="mt-1 text-xs text-ink-3">
              Ask rho on your Personal Desk to watch something daily, or create a scheduled/event routine directly.
            </p>
            <button
              type="button"
              onClick={() => setCreateOpen(true)}
              className="mt-4 inline-flex items-center gap-1.5 rounded-lg bg-brand px-3.5 py-1.5 text-xs font-medium text-brand-ink"
            >
              <Plus className="h-3.5 w-3.5" /> Create routine
            </button>
          </div>
        ) : (
          <div className="grid grid-cols-1 gap-4 xl:grid-cols-2">
            {filteredRoutines.map((row) => {
              const isEvent = row.kind === "event";
              const isCheckIn = row.does === "check_in";
              return (
                <article key={`${row.kind}-${row.public_id}`} className="sa-card sa-card--interactive flex flex-col justify-between p-4">
                  <div>
                    <div className="flex items-start justify-between gap-3">
                      <div className="flex min-w-0 items-center gap-2">
                        <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-lg bg-module text-ink-2">
                          {isEvent ? <Zap className="h-3.5 w-3.5 text-brand" /> : <CalendarClock className="h-3.5 w-3.5 text-brand" />}
                        </span>
                        <div className="min-w-0">
                          <h2 className="truncate text-sm font-semibold text-ink">
                            {row.name || "Untitled routine"}
                          </h2>
                          <div className="text-[11.5px] text-ink-2">{formatRoutineStarts(row)}</div>
                        </div>
                      </div>

                      <div className="flex shrink-0 items-center gap-1.5">
                        <span
                          className={`rounded-full px-2 py-0.5 text-[11px] font-medium ${
                            isCheckIn ? "bg-module text-ink-2" : "bg-brand-soft text-brand"
                          }`}
                        >
                          {isCheckIn ? "Silent check-in" : "Act & report"}
                        </span>
                        <span
                          className={`rounded-full px-2 py-0.5 text-[11px] font-medium ${
                            row.status === "active"
                              ? "bg-ok-soft text-ok"
                              : row.status === "observe"
                                ? "bg-warn-soft text-warn-ink"
                                : "bg-module text-ink-3"
                          }`}
                        >
                          {row.status}
                        </span>
                      </div>
                    </div>

                    <p className="mt-3 line-clamp-3 rounded-xl bg-module/60 px-3.5 py-2.5 text-xs leading-relaxed text-ink">
                      {row.what}
                    </p>
                  </div>

                  <div className="mt-3.5 flex items-center justify-between border-t border-line-subtle pt-3">
                    <div className="text-[11px] text-ink-3">
                      {row.next_run_at ? `Next: ${new Date(row.next_run_at).toLocaleString()}` : isEvent ? "Triggered by channel gate" : ""}
                    </div>
                    <div className="flex items-center gap-1.5">
                      {row.conversation_public_id && workspaceId ? (
                        <button
                          type="button"
                          onClick={() => {
                            shell.conversations.select(row.conversation_public_id!, { workspace: workspaceId });
                            shell.navigate("conversation");
                          }}
                          className="inline-flex items-center gap-1 rounded-lg px-2.5 py-1 text-xs font-medium text-ink-2 hover:bg-hover hover:text-ink"
                        >
                          Thread <ArrowUpRight className="h-3 w-3" />
                        </button>
                      ) : null}
                      <button
                        type="button"
                        onClick={() => toggleRoutine(row)}
                        className="inline-flex items-center gap-1 rounded-lg border border-line bg-surface px-2.5 py-1 text-xs font-medium text-ink hover:bg-hover"
                      >
                        {row.enabled ? <Pause className="h-3 w-3" /> : <Play className="h-3 w-3" />}
                        {row.enabled ? "Pause" : "Resume"}
                      </button>
                      <button
                        type="button"
                        aria-label={`Remove ${row.name}`}
                        onClick={() => removeRoutine(row)}
                        className="rounded-lg p-1.5 text-ink-3 hover:bg-danger-soft hover:text-danger"
                      >
                        <Trash2 className="h-3.5 w-3.5" />
                      </button>
                    </div>
                  </div>
                </article>
              );
            })}
          </div>
        )}
      </div>

      {/* Create Routine Modal */}
      <Modal
        open={createOpen}
        onClose={() => setCreateOpen(false)}
        title="New routine"
        description="Define when rho wakes up and whether it acts directly or checks in silently."
      >
        <form
          className="space-y-4"
          onSubmit={(e) => {
            e.preventDefault();
            submitCreate();
          }}
        >
          <div className="grid grid-cols-2 gap-2">
            {(
              [
                ["time", "Time schedule", "Daily or recurring interval"],
                ["event", "Channel event", "When a source receives matching input"],
              ] as const
            ).map(([k, title, desc]) => (
              <button
                key={k}
                type="button"
                onClick={() => setKind(k)}
                className={`rounded-xl border p-3 text-left transition-colors ${
                  kind === k ? "border-brand bg-brand-soft/40" : "border-line bg-surface hover:border-stroke"
                }`}
              >
                <div className="text-xs font-semibold text-ink">{title}</div>
                <div className="mt-0.5 text-[11px] text-ink-3">{desc}</div>
              </button>
            ))}
          </div>

          <div>
            <label className="block text-xs font-medium text-ink mb-1">Routine name</label>
            <input
              type="text"
              value={name}
              onChange={(e) => setName(e.target.value)}
              placeholder="e.g. Morning invoice & commitment check"
              className="w-full rounded-lg border border-line bg-surface px-3 py-2 text-xs text-ink focus:border-brand focus:outline-none"
            />
          </div>

          <div>
            <label className="block text-xs font-medium text-ink mb-1">What should rho do?</label>
            <textarea
              rows={3}
              required
              value={what}
              onChange={(e) => setWhat(e.target.value)}
              placeholder="Describe the check or task clearly…"
              className="w-full rounded-lg border border-line bg-surface px-3 py-2 text-xs text-ink focus:border-brand focus:outline-none"
            />
          </div>

          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            <div>
              <label className="block text-xs font-medium text-ink mb-1">Attention behavior</label>
              <select
                value={does}
                onChange={(e) => setDoes(e.target.value as RoutineDoes)}
                className="w-full rounded-lg border border-line bg-surface px-3 py-2 text-xs text-ink focus:border-brand focus:outline-none"
              >
                <option value="check_in">Silent check-in (interrupt only if needed)</option>
                <option value="act">Act & report outcome</option>
              </select>
            </div>

            {kind === "time" ? (
              <div>
                <label className="block text-xs font-medium text-ink mb-1">Cadence</label>
                <select
                  value={scheduleKind}
                  onChange={(e) => setScheduleKind(e.target.value as "daily" | "interval")}
                  className="w-full rounded-lg border border-line bg-surface px-3 py-2 text-xs text-ink focus:border-brand focus:outline-none"
                >
                  <option value="daily">Daily at fixed time</option>
                  <option value="interval">Every N hours</option>
                </select>
              </div>
            ) : (
              <div>
                <label className="block text-xs font-medium text-ink mb-1">Source key</label>
                <input
                  type="text"
                  value={sourceKey}
                  onChange={(e) => setSourceKey(e.target.value)}
                  placeholder="* or webhook:github"
                  className="w-full rounded-lg border border-line bg-surface px-3 py-2 text-xs text-ink focus:border-brand focus:outline-none"
                />
              </div>
            )}
          </div>

          {kind === "time" ? (
            scheduleKind === "daily" ? (
              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label className="block text-xs font-medium text-ink mb-1">Time (HH:MM)</label>
                  <input
                    type="text"
                    value={timeOfDay}
                    onChange={(e) => setTimeOfDay(e.target.value)}
                    className="w-full rounded-lg border border-line bg-surface px-3 py-2 text-xs text-ink focus:border-brand focus:outline-none"
                  />
                </div>
                <div>
                  <label className="block text-xs font-medium text-ink mb-1">Timezone</label>
                  <input
                    type="text"
                    value={timezone}
                    onChange={(e) => setTimezone(e.target.value)}
                    className="w-full rounded-lg border border-line bg-surface px-3 py-2 text-xs text-ink focus:border-brand focus:outline-none"
                  />
                </div>
              </div>
            ) : (
              <div>
                <label className="block text-xs font-medium text-ink mb-1">Every (hours)</label>
                <input
                  type="number"
                  min={1}
                  max={168}
                  value={everyHours}
                  onChange={(e) => setEveryHours(e.target.value)}
                  className="w-full rounded-lg border border-line bg-surface px-3 py-2 text-xs text-ink focus:border-brand focus:outline-none"
                />
              </div>
            )
          ) : (
            <div>
              <label className="block text-xs font-medium text-ink mb-1">Keyword / text filter (optional)</label>
              <input
                type="text"
                value={pattern}
                onChange={(e) => setPattern(e.target.value)}
                placeholder="e.g. invoice, urgent, review requested"
                className="w-full rounded-lg border border-line bg-surface px-3 py-2 text-xs text-ink focus:border-brand focus:outline-none"
              />
            </div>
          )}

          <div className="flex justify-end gap-2 border-t border-line pt-3">
            <button
              type="button"
              onClick={() => setCreateOpen(false)}
              className="rounded-lg border border-line px-3.5 py-1.5 text-xs font-medium text-ink hover:bg-hover"
            >
              Cancel
            </button>
            <button
              type="submit"
              disabled={saving || !what.trim()}
              className="rounded-lg bg-brand px-4 py-1.5 text-xs font-medium text-brand-ink disabled:opacity-50"
            >
              {saving ? "Saving…" : "Save routine"}
            </button>
          </div>
        </form>
      </Modal>

      {/* Attention Policy Modal */}
      <Modal
        open={attentionOpen}
        onClose={() => setAttentionOpen(false)}
        title="Attention & quiet hours"
        description="Protect your focus: cap daily proactive pings and hold non-urgent outreach during quiet hours."
      >
        <form
          className="space-y-4"
          onSubmit={(e) => {
            e.preventDefault();
            saveAttention();
          }}
        >
          <label className="flex items-center justify-between rounded-xl border border-line p-3">
            <div>
              <div className="text-xs font-semibold text-ink">Enable quiet hours</div>
              <div className="text-[11px] text-ink-3">Hold non-urgent proactive messages until morning</div>
            </div>
            <input
              type="checkbox"
              checked={quietEnabled}
              onChange={(e) => setQuietEnabled(e.target.checked)}
              className="h-4 w-4 accent-blue-600"
            />
          </label>

          <div className="grid grid-cols-3 gap-2.5">
            <div>
              <label className="block text-xs font-medium text-ink mb-1">Start</label>
              <input
                type="text"
                value={quietStart}
                onChange={(e) => setQuietStart(e.target.value)}
                className="w-full rounded-lg border border-line bg-surface px-3 py-1.5 text-xs text-ink"
              />
            </div>
            <div>
              <label className="block text-xs font-medium text-ink mb-1">End</label>
              <input
                type="text"
                value={quietEnd}
                onChange={(e) => setQuietEnd(e.target.value)}
                className="w-full rounded-lg border border-line bg-surface px-3 py-1.5 text-xs text-ink"
              />
            </div>
            <div>
              <label className="block text-xs font-medium text-ink mb-1">Timezone</label>
              <input
                type="text"
                value={quietTz}
                onChange={(e) => setQuietTz(e.target.value)}
                className="w-full rounded-lg border border-line bg-surface px-3 py-1.5 text-xs text-ink"
              />
            </div>
          </div>

          <div>
            <label className="block text-xs font-medium text-ink mb-1">Daily proactive outreach cap</label>
            <input
              type="number"
              min={0}
              max={100}
              value={dailyCap}
              onChange={(e) => setDailyCap(e.target.value)}
              className="w-full rounded-lg border border-line bg-surface px-3 py-1.5 text-xs text-ink"
            />
          </div>

          <div className="flex justify-end gap-2 border-t border-line pt-3">
            <button
              type="button"
              onClick={() => setAttentionOpen(false)}
              className="rounded-lg border border-line px-3.5 py-1.5 text-xs font-medium text-ink"
            >
              Cancel
            </button>
            <button
              type="submit"
              disabled={saving}
              className="rounded-lg bg-brand px-4 py-1.5 text-xs font-medium text-brand-ink"
            >
              Save policy
            </button>
          </div>
        </form>
      </Modal>

      {/* Observed Events Modal */}
      <Modal
        open={obsOpen}
        onClose={() => setObsOpen(false)}
        title="Observed channel events"
        description="Zero-LLM-token gate audit log showing how incoming events matched your rules."
      >
        <div className="space-y-2">
          {observations.map((obs, idx) => (
            <div key={idx} className="rounded-xl border border-line bg-module/40 p-3 text-xs">
              <div className="flex items-center justify-between">
                <span className="font-semibold text-ink">{obs.source_key}</span>
                <span className="rounded-full bg-surface px-2 py-0.5 text-[11px] font-medium text-ink-2 border border-line">
                  {obs.decision}
                </span>
              </div>
              {obs.excerpt ? <p className="mt-1 text-ink-2">{obs.excerpt}</p> : null}
            </div>
          ))}
        </div>
      </Modal>
    </div>
  );
}
