import {
  Bot,
  Layers,
  Plus,
  Radio,
  RefreshCw,
  Send,
  Trash2,
  Webhook,
} from "lucide-react";
import { useCallback, useEffect, useMemo, useState } from "react";
import { SlotHost } from "../bridge/SlotHost";
import { useObservable } from "../bridge/hooks";
import { Modal } from "../components/Modal";
import type {
  ChannelSource,
  ChannelsOverview,
  GateAcceptMode,
  ShellBridge,
  SlotComponent,
} from "../types";

type ChannelsTab = "sources" | "telegram" | "peers";

export function ChannelsPeersWorkbench({
  shell,
  botsPageFactory,
  visible = true,
}: {
  shell: ShellBridge;
  botsPageFactory: (props: Record<string, unknown>) => SlotComponent;
  visible?: boolean;
}) {
  const wsState = useObservable(shell.workspaces.state);
  const inventoryState = useObservable(shell.inventory.state);
  const workspaceId = wsState.current;

  const [tab, setTab] = useState<ChannelsTab>(() => {
    const item = shell.router.read().item;
    if (item === "telegram" || item === "peers") return item;
    return "sources";
  });

  useEffect(() => {
    const stop = shell.router.subscribe((addr) => {
      if (addr.panel === "channels") {
        if (addr.item === "telegram" || addr.item === "peers" || addr.item === "sources") {
          setTab(addr.item);
        }
      }
    });
    return stop;
  }, [shell]);

  const [overview, setOverview] = useState<ChannelsOverview>({
    sources: [],
    attention_policy: {},
    observations: [],
    outbox_messages: [],
    active_adapters: [],
  });
  const [error, setError] = useState("");
  const [sourceModalOpen, setSourceModalOpen] = useState(false);
  const [webhookModalOpen, setWebhookModalOpen] = useState(false);

  // Source Modal State
  const [srcKey, setSrcKey] = useState("webhook:inbox");
  const [srcName, setSrcName] = useState("External Webhook");
  const [srcMode, setSrcMode] = useState<GateAcceptMode>("observe");
  const [srcTarget, setSrcTarget] = useState("personal");

  // Webhook Test Modal State
  const [whSource, setWhSource] = useState("webhook:inbox");
  const [whThread, setWhThread] = useState("thread-1");
  const [whText, setWhText] = useState("");
  const [saving, setSaving] = useState(false);

  const refresh = useCallback(async () => {
    if (!workspaceId) return;
    try {
      const res = await shell.call<{ channels: ChannelsOverview }>(
        `/channels?workspace_public_id=${encodeURIComponent(workspaceId)}`,
      );
      setOverview(res.channels);
      if (res.channels.sources.length > 0) {
        setWhSource((prev) => prev || res.channels.sources[0].source_key);
      }
      setError("");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not load channels");
    }
  }, [shell, workspaceId]);

  useEffect(() => {
    if (visible && tab === "sources") refresh();
  }, [refresh, tab, visible]);

  const telegramSlotFactory = useMemo(() => {
    const entry = shell.slots.entries("main").find((e) => e.cell === "telegram");
    return entry?.component ?? null;
  }, [inventoryState.plugins, shell.slots]);

  const updateSourceMode = async (src: ChannelSource, nextMode: GateAcceptMode) => {
    try {
      await shell.call("/channels/sources", {
        method: "PUT",
        body: {
          source_key: src.source_key,
          name: src.name,
          kind: src.kind,
          enabled: src.enabled,
          target: src.target,
          accept_mode: nextMode,
        },
      });
      shell.toast(`${src.name} gate set to ${nextMode}`, { tone: "success" });
      await refresh();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not update gate mode");
    }
  };

  const saveSource = async () => {
    if (!srcKey.trim() || !srcName.trim()) return;
    setSaving(true);
    try {
      await shell.call("/channels/sources", {
        method: "PUT",
        body: {
          source_key: srcKey.trim(),
          name: srcName.trim(),
          kind: "webhook",
          enabled: true,
          target: srcTarget.trim() || "personal",
          accept_mode: srcMode,
        },
      });
      setSourceModalOpen(false);
      shell.toast("Channel source saved", { tone: "success" });
      await refresh();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not save source");
    } finally {
      setSaving(false);
    }
  };

  const removeSource = async (sourceKey: string) => {
    try {
      await shell.call("/channels/sources/rm", { method: "POST", body: { source_key: sourceKey } });
      shell.toast("Source removed", { tone: "success" });
      await refresh();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not remove source");
    }
  };

  const triggerTestWebhook = async () => {
    if (!workspaceId || !whSource.trim() || !whText.trim()) return;
    setSaving(true);
    try {
      const res = await shell.call<{ decision?: string }>("/channels/webhooks/ingest", {
        method: "POST",
        body: {
          workspace_public_id: workspaceId,
          source_key: whSource.trim(),
          external_id: `evt-${Date.now()}`,
          thread_key: whThread.trim() || "default",
          text: whText.trim(),
          addressed: true,
        },
      });
      setWebhookModalOpen(false);
      setWhText("");
      shell.toast(`Event ingested (${res.decision || "ok"})`, { tone: "success" });
      await refresh();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Webhook test failed");
    } finally {
      setSaving(false);
    }
  };

  const drainOutbox = async () => {
    if (!workspaceId) return;
    try {
      await shell.call("/channels/outbox/drain", {
        method: "POST",
        body: { workspace_public_id: workspaceId },
      });
      shell.toast("Outbox drained", { tone: "success" });
      await refresh();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not drain outbox");
    }
  };

  const switchTab = (next: ChannelsTab) => {
    setTab(next);
    shell.router.push({ panel: "channels", item: next, conversation: null, workspace: null });
  };

  return (
    <div className="sa-workbench sa-animate-in">
      {/* Header */}
      <header className="flex flex-wrap items-center justify-between gap-3 border-b border-line px-6 py-4">
        <div className="flex flex-wrap items-center gap-4">
          <div>
            <h1 className="text-lg font-semibold tracking-tight text-ink">Channels & Peers</h1>
            <p className="mt-0.5 text-xs text-ink-2">
              Personal reach connectors, deterministic `off / observe / auto` intake gates, and scoped Peer bots.
            </p>
          </div>

          <div className="inline-flex rounded-xl border border-line bg-module p-0.5">
            <button
              type="button"
              onClick={() => switchTab("sources")}
              className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-medium transition-colors ${
                tab === "sources" ? "bg-surface text-ink shadow-xs" : "text-ink-2 hover:text-ink"
              }`}
            >
              <Radio className="h-3.5 w-3.5" /> Sources & Gate
            </button>
            <button
              type="button"
              onClick={() => switchTab("telegram")}
              className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-medium transition-colors ${
                tab === "telegram" ? "bg-surface text-ink shadow-xs" : "text-ink-2 hover:text-ink"
              }`}
            >
              <Send className="h-3.5 w-3.5" /> Telegram Reach
            </button>
            <button
              type="button"
              onClick={() => switchTab("peers")}
              className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-medium transition-colors ${
                tab === "peers" ? "bg-surface text-ink shadow-xs" : "text-ink-2 hover:text-ink"
              }`}
            >
              <Layers className="h-3.5 w-3.5" /> Scoped Peers (Bots)
            </button>
          </div>
        </div>

        {tab === "sources" ? (
          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={() => setWebhookModalOpen(true)}
              className="inline-flex items-center gap-1.5 rounded-lg border border-line bg-surface px-3 py-1.5 text-xs font-medium text-ink hover:bg-hover"
            >
              <Webhook className="h-3.5 w-3.5" /> Test event
            </button>
            <button
              type="button"
              onClick={() => setSourceModalOpen(true)}
              className="inline-flex items-center gap-1.5 rounded-lg bg-brand px-3 py-1.5 text-xs font-medium text-brand-ink hover:opacity-90"
            >
              <Plus className="h-3.5 w-3.5" /> Add source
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
        ) : null}
      </header>

      {error ? (
        <div role="alert" className="mx-6 mt-3 rounded-xl border border-danger/30 bg-danger-soft px-4 py-2.5 text-xs text-danger">
          {error}
        </div>
      ) : null}

      {tab === "sources" ? (
        <div className="min-h-0 flex-1 space-y-6 overflow-y-auto p-6">
          {/* Sources Grid */}
          <section>
            <div className="mb-3 flex items-center justify-between">
              <h2 className="text-xs font-semibold uppercase tracking-wider text-ink-3">
                Intake Sources ({overview.sources.length})
              </h2>
              {overview.active_adapters.length > 0 ? (
                <span className="text-[11px] text-ok font-medium">
                  Active outbound adapters: {overview.active_adapters.join(", ")}
                </span>
              ) : null}
            </div>

            {overview.sources.length === 0 ? (
              <div className="rounded-2xl border border-dashed border-line px-6 py-12 text-center">
                <Radio className="mx-auto mb-2 h-7 w-7 text-ink-3" />
                <div className="text-sm font-medium text-ink">No external webhook sources registered</div>
                <p className="mt-1 text-xs text-ink-3">
                  Start new sources in `observe` mode to verify event volume at zero LLM token cost before switching to `auto`.
                </p>
              </div>
            ) : (
              <div className="grid grid-cols-1 gap-3.5 xl:grid-cols-2">
                {overview.sources.map((src) => (
                  <div key={src.source_key} className="sa-card flex flex-wrap items-center justify-between gap-3 p-4">
                    <div>
                      <div className="flex items-center gap-2">
                        <span className="text-sm font-semibold text-ink">{src.name}</span>
                        <code className="rounded bg-module px-1.5 py-0.5 font-mono text-[11px] text-ink-2">
                          {src.source_key}
                        </code>
                      </div>
                      <div className="mt-1 text-xs text-ink-3">
                        Routes to:{" "}
                        <span className="font-medium text-ink-2">
                          {src.target === "personal" ? "Personal Desk (Owner)" : src.target}
                        </span>
                      </div>
                    </div>

                    <div className="flex items-center gap-2">
                      <div className="inline-flex rounded-lg border border-line bg-module p-0.5">
                        {(["off", "observe", "auto"] as const).map((m) => (
                          <button
                            key={m}
                            type="button"
                            onClick={() => updateSourceMode(src, m)}
                            className={`rounded-md px-2.5 py-1 text-[11px] font-medium capitalize transition-colors ${
                              src.accept_mode === m
                                ? m === "auto"
                                  ? "bg-ok-soft text-ok shadow-xs"
                                  : m === "observe"
                                    ? "bg-warn-soft text-warn-ink shadow-xs"
                                    : "bg-surface text-ink shadow-xs"
                                : "text-ink-3 hover:text-ink"
                            }`}
                          >
                            {m}
                          </button>
                        ))}
                      </div>
                      <button
                        type="button"
                        aria-label={`Remove ${src.source_key}`}
                        onClick={() => removeSource(src.source_key)}
                        className="rounded-lg p-1.5 text-ink-3 hover:bg-danger-soft hover:text-danger"
                      >
                        <Trash2 className="h-3.5 w-3.5" />
                      </button>
                    </div>
                  </div>
                ))}
              </div>
            )}
          </section>

          {/* Two-Column Outbox & Observations */}
          <div className="grid grid-cols-1 gap-6 xl:grid-cols-2">
            <section className="sa-card p-4">
              <div className="mb-3 flex items-center justify-between">
                <div>
                  <h3 className="text-sm font-semibold text-ink">Durable Outbox Queue</h3>
                  <p className="text-[11px] text-ink-3">Lease-claimed replies delivered to external channels</p>
                </div>
                <button
                  type="button"
                  onClick={drainOutbox}
                  className="rounded-lg border border-line bg-surface px-2.5 py-1 text-xs font-medium text-ink hover:bg-hover"
                >
                  Drain now
                </button>
              </div>
              {overview.outbox_messages.length === 0 ? (
                <div className="py-6 text-center text-xs text-ink-3">Outbox is empty.</div>
              ) : (
                <div className="space-y-2 max-h-64 overflow-y-auto">
                  {overview.outbox_messages.map((msg) => (
                    <div key={msg.public_id} className="rounded-xl border border-line bg-module/40 p-2.5 text-xs">
                      <div className="flex items-center justify-between gap-2">
                        <span className="font-mono font-medium text-ink">
                          {msg.channel_key} · {msg.thread_key}
                        </span>
                        <span className="rounded-full bg-surface px-2 py-0.5 text-[10.5px] font-medium border border-line">
                          {msg.status}
                        </span>
                      </div>
                      <p className="mt-1 line-clamp-2 text-ink-2">{msg.body}</p>
                    </div>
                  ))}
                </div>
              )}
            </section>

            <section className="sa-card p-4">
              <div className="mb-3">
                <h3 className="text-sm font-semibold text-ink">Recent Gate Decisions</h3>
                <p className="text-[11px] text-ink-3">Deterministic filter outcomes (`would_accept`, `accepted`, `ignored`)</p>
              </div>
              {overview.observations.length === 0 ? (
                <div className="py-6 text-center text-xs text-ink-3">No gate observations recorded yet.</div>
              ) : (
                <div className="space-y-2 max-h-64 overflow-y-auto">
                  {overview.observations.map((obs, idx) => (
                    <div key={idx} className="rounded-xl border border-line bg-module/40 p-2.5 text-xs">
                      <div className="flex items-center justify-between">
                        <span className="font-mono font-medium text-ink">{obs.source_key}</span>
                        <span className="rounded-full bg-surface px-2 py-0.5 text-[10.5px] font-medium border border-line">
                          {obs.decision}
                        </span>
                      </div>
                      {obs.excerpt ? <p className="mt-1 line-clamp-2 text-ink-2">{obs.excerpt}</p> : null}
                    </div>
                  ))}
                </div>
              )}
            </section>
          </div>
        </div>
      ) : tab === "telegram" ? (
        <div className="min-h-0 flex-1 overflow-y-auto">
          {telegramSlotFactory ? (
            <SlotHost factory={telegramSlotFactory} slotProps={{ visible }} className="h-full" />
          ) : (
            <div className="mx-auto my-12 max-w-md rounded-2xl border border-dashed border-line p-8 text-center">
              <Bot className="mx-auto mb-2.5 h-8 w-8 text-ink-3" />
              <div className="text-sm font-semibold text-ink">Telegram connector is disabled</div>
              <p className="mt-1 text-xs text-ink-3">
                Enable the Telegram ingress plugin in Settings → Plugins to connect your Personal Agent or Peer bots to Telegram.
              </p>
              <button
                type="button"
                onClick={() => shell.openPlugin("rho.ingress_telegram")}
                className="mt-4 rounded-lg bg-brand px-4 py-1.5 text-xs font-medium text-brand-ink"
              >
                Open Telegram plugin settings
              </button>
            </div>
          )}
        </div>
      ) : (
        <div className="min-h-0 flex-1 overflow-y-auto">
          <SlotHost factory={botsPageFactory} slotProps={{ visible }} className="h-full" />
        </div>
      )}

      {/* Register Source Modal */}
      <Modal
        open={sourceModalOpen}
        onClose={() => setSourceModalOpen(false)}
        title="Register channel source"
        description="Configure an external event source and its intake gate."
      >
        <form
          className="space-y-3.5"
          onSubmit={(e) => {
            e.preventDefault();
            saveSource();
          }}
        >
          <div className="grid grid-cols-2 gap-3">
            <div>
              <label className="block text-xs font-medium text-ink mb-1">Source key</label>
              <input
                type="text"
                required
                value={srcKey}
                onChange={(e) => setSrcKey(e.target.value)}
                placeholder="webhook:github"
                className="w-full rounded-lg border border-line bg-surface px-3 py-2 font-mono text-xs text-ink"
              />
            </div>
            <div>
              <label className="block text-xs font-medium text-ink mb-1">Display name</label>
              <input
                type="text"
                required
                value={srcName}
                onChange={(e) => setSrcName(e.target.value)}
                placeholder="GitHub Notifications"
                className="w-full rounded-lg border border-line bg-surface px-3 py-2 text-xs text-ink"
              />
            </div>
          </div>
          <div className="grid grid-cols-2 gap-3">
            <div>
              <label className="block text-xs font-medium text-ink mb-1">Initial gate mode</label>
              <select
                value={srcMode}
                onChange={(e) => setSrcMode(e.target.value as GateAcceptMode)}
                className="w-full rounded-lg border border-line bg-surface px-3 py-2 text-xs text-ink"
              >
                <option value="observe">Observe (audit only, 0 tokens)</option>
                <option value="auto">Auto (wake target agent)</option>
                <option value="off">Off</option>
              </select>
            </div>
            <div>
              <label className="block text-xs font-medium text-ink mb-1">Target agent</label>
              <input
                type="text"
                value={srcTarget}
                onChange={(e) => setSrcTarget(e.target.value)}
                placeholder="personal"
                className="w-full rounded-lg border border-line bg-surface px-3 py-2 font-mono text-xs text-ink"
              />
            </div>
          </div>
          <div className="flex justify-end gap-2 border-t border-line pt-3">
            <button
              type="button"
              onClick={() => setSourceModalOpen(false)}
              className="rounded-lg border border-line px-3.5 py-1.5 text-xs font-medium text-ink"
            >
              Cancel
            </button>
            <button
              type="submit"
              disabled={saving}
              className="rounded-lg bg-brand px-4 py-1.5 text-xs font-medium text-brand-ink"
            >
              Save source
            </button>
          </div>
        </form>
      </Modal>

      {/* Simulate Webhook Modal */}
      <Modal
        open={webhookModalOpen}
        onClose={() => setWebhookModalOpen(false)}
        title="Simulate incoming event"
        description="Send a synthetic event through the Gate to verify observe/auto rules."
      >
        <form
          className="space-y-3.5"
          onSubmit={(e) => {
            e.preventDefault();
            triggerTestWebhook();
          }}
        >
          <div className="grid grid-cols-2 gap-3">
            <div>
              <label className="block text-xs font-medium text-ink mb-1">Source key</label>
              <input
                type="text"
                required
                value={whSource}
                onChange={(e) => setWhSource(e.target.value)}
                className="w-full rounded-lg border border-line bg-surface px-3 py-2 font-mono text-xs text-ink"
              />
            </div>
            <div>
              <label className="block text-xs font-medium text-ink mb-1">External thread key</label>
              <input
                type="text"
                required
                value={whThread}
                onChange={(e) => setWhThread(e.target.value)}
                className="w-full rounded-lg border border-line bg-surface px-3 py-2 font-mono text-xs text-ink"
              />
            </div>
          </div>
          <div>
            <label className="block text-xs font-medium text-ink mb-1">Event text / summary</label>
            <textarea
              rows={4}
              required
              value={whText}
              onChange={(e) => setWhText(e.target.value)}
              placeholder="e.g. Cloud vendor invoice #2026-11 ($1,280) arrived and needs approval."
              className="w-full rounded-lg border border-line bg-surface p-3 text-xs text-ink"
            />
          </div>
          <div className="flex justify-end gap-2 border-t border-line pt-3">
            <button
              type="button"
              onClick={() => setWebhookModalOpen(false)}
              className="rounded-lg border border-line px-3.5 py-1.5 text-xs font-medium text-ink"
            >
              Cancel
            </button>
            <button
              type="submit"
              disabled={saving}
              className="rounded-lg bg-brand px-4 py-1.5 text-xs font-medium text-brand-ink"
            >
              Send event
            </button>
          </div>
        </form>
      </Modal>
    </div>
  );
}
