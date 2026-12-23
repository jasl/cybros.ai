import {
  BookOpen,
  CalendarClock,
  Inbox,
  Layers,
  MessageSquarePlus,
  Radio,
  Search,
  Settings,
  Sparkles,
  Wrench,
} from "lucide-react";
import { type ReactNode, useEffect, useMemo, useRef, useState } from "react";
import { openChannelsTab, openKnowledgeTab, openPersonalDesk } from "../bridge/actions";
import { useObservable, useSuperagentCounts } from "../bridge/hooks";
import type { ShellBridge } from "../types";

interface CommandItem {
  id: string;
  group: string;
  label: string;
  subtitle?: string;
  badge?: string;
  icon: ReactNode;
  run: () => void;
}

export function CommandPalette({ shell }: { shell: ShellBridge }) {
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState("");
  const [activeIndex, setActiveIndex] = useState(0);
  const inputRef = useRef<HTMLInputElement | null>(null);
  const dialogRef = useRef<HTMLDialogElement | null>(null);

  const wsState = useObservable(shell.workspaces.state);
  const convList = useObservable(shell.conversations.list);
  const { needsYou, skillDrafts } = useSuperagentCounts(shell.call, wsState.current);

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "k") {
        event.preventDefault();
        setOpen((prev) => !prev);
      }
    };
    const onOpenEvent = () => setOpen(true);
    window.addEventListener("keydown", onKey);
    window.addEventListener("rho:open-command-palette", onOpenEvent);
    return () => {
      window.removeEventListener("keydown", onKey);
      window.removeEventListener("rho:open-command-palette", onOpenEvent);
    };
  }, []);

  useEffect(() => {
    const dialog = dialogRef.current;
    if (!dialog) return;
    if (open) {
      setQuery("");
      setActiveIndex(0);
      if (!dialog.open) {
        if (typeof dialog.showModal === "function") dialog.showModal();
        else dialog.setAttribute("open", "");
      }
      queueMicrotask(() => inputRef.current?.focus());
    } else if (dialog.open) {
      if (typeof dialog.close === "function") dialog.close();
      else dialog.removeAttribute("open");
    }
  }, [open]);

  const items = useMemo<CommandItem[]>(() => {
    const core: CommandItem[] = [
      {
        id: "desk",
        group: "Superagent",
        label: "Personal Desk",
        subtitle: "Your primary ongoing stream across WebUI and personal reach",
        icon: <Sparkles className="h-4 w-4 text-brand" />,
        run: () => openPersonalDesk(shell),
      },
      {
        id: "inbox",
        group: "Superagent",
        label: "Inbox · Whose Turn",
        subtitle: "Triage decisions, background runs, snoozed work and deliverables",
        badge: needsYou > 0 ? `${needsYou} needs you` : undefined,
        icon: <Inbox className="h-4 w-4" />,
        run: () => shell.navigate("inbox"),
      },
      {
        id: "routines",
        group: "Superagent",
        label: "Routines",
        subtitle: "Scheduled check-ins, recurring tasks and event-triggered automations",
        icon: <CalendarClock className="h-4 w-4" />,
        run: () => shell.navigate("routines"),
      },
      {
        id: "memory",
        group: "Knowledge",
        label: "Knowledge · Memory Wiki",
        subtitle: "Browse agent/, speaker/ and workspace/ memory pages",
        icon: <BookOpen className="h-4 w-4" />,
        run: () => openKnowledgeTab(shell, "memory"),
      },
      {
        id: "skills",
        group: "Knowledge",
        label: "Knowledge · Skills & Proposals",
        subtitle: "Review proposed skill drafts and manage reusable skills",
        badge: skillDrafts > 0 ? `${skillDrafts} draft` : undefined,
        icon: <Wrench className="h-4 w-4" />,
        run: () => openKnowledgeTab(shell, "skills"),
      },
      {
        id: "new-task",
        group: "Actions",
        label: "New standalone task thread",
        subtitle: "Open a dedicated conversation for focused engineering or side work",
        icon: <MessageSquarePlus className="h-4 w-4" />,
        run: () => {
          shell.navigate("conversation");
          shell.conversations.startNew();
        },
      },
      {
        id: "channels",
        group: "Connections & System",
        label: "Channels & Peers",
        subtitle: "Sources, off/observe/auto gate, Telegram reach and scoped Peer bots",
        icon: <Radio className="h-4 w-4" />,
        run: () => openChannelsTab(shell, "sources"),
      },
      {
        id: "peers",
        group: "Connections & System",
        label: "Scoped Peers (Bots)",
        subtitle: "Configure external or group-scoped Peer identities",
        icon: <Layers className="h-4 w-4" />,
        run: () => openChannelsTab(shell, "peers"),
      },
      {
        id: "settings",
        group: "Connections & System",
        label: "Settings · Presets, Defaults & Plugins",
        subtitle: "Configure agent presets, subagent roles, plugins and Nexus models",
        icon: <Settings className="h-4 w-4" />,
        run: () => shell.settings.open("general"),
      },
      {
        id: "settings-plugins",
        group: "Connections & System",
        label: "Settings · Plugins",
        subtitle: "Manage installed capabilities and runtime extensions",
        icon: <Settings className="h-4 w-4" />,
        run: () => shell.settings.open("plugins"),
      },
      {
        id: "settings-nexus",
        group: "Connections & System",
        label: "Settings · Nexus Model Providers",
        subtitle: "Manage model providers, API keys and discovered models",
        icon: <Settings className="h-4 w-4" />,
        run: () => shell.settings.open("nexus"),
      },
    ];

    const threadRows = convList.rows ?? convList.items ?? [];
    const threads: CommandItem[] = threadRows.slice(0, 15).map((conv) => ({
      id: `conv-${conv.public_id}`,
      group: "Active Threads",
      label: conv.title || "Untitled conversation",
      subtitle: conv.public_id,
      icon: <MessageSquarePlus className="h-4 w-4 text-ink-3" />,
      run: () => {
        shell.conversations.select(conv.public_id, { workspace: conv.workspace_public_id });
        shell.navigate("conversation");
      },
    }));

    const q = query.trim().toLowerCase();
    const all = [...core, ...threads];
    if (!q) return all;
    return all.filter(
      (item) =>
        item.label.toLowerCase().includes(q) ||
        item.group.toLowerCase().includes(q) ||
        (item.subtitle && item.subtitle.toLowerCase().includes(q)),
    );
  }, [convList.items, convList.rows, needsYou, query, shell, skillDrafts]);

  useEffect(() => {
    setActiveIndex(0);
  }, [query]);

  if (!open) return null;

  const execute = (item: CommandItem | undefined) => {
    if (!item) return;
    setOpen(false);
    item.run();
  };

  return (
    <dialog
      ref={dialogRef}
      aria-label="Command palette"
      className="sa-dialog max-w-xl"
      onCancel={(e) => {
        e.preventDefault();
        setOpen(false);
      }}
      onClick={(e) => {
        if (e.target === dialogRef.current) setOpen(false);
      }}
    >
      <div className="flex flex-col max-h-[72vh]">
        <div className="flex items-center gap-3 border-b border-line px-4 py-3">
          <Search className="h-4 w-4 shrink-0 text-ink-3" />
          <input
            ref={inputRef}
            type="text"
            value={query}
            placeholder="Jump to Desk, Inbox, Routines, Memory, Skills, or search threads…"
            onChange={(e) => setQuery(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === "ArrowDown") {
                e.preventDefault();
                setActiveIndex((idx) => (items.length ? (idx + 1) % items.length : 0));
              } else if (e.key === "ArrowUp") {
                e.preventDefault();
                setActiveIndex((idx) => (items.length ? (idx - 1 + items.length) % items.length : 0));
              } else if (e.key === "Enter") {
                e.preventDefault();
                execute(items[activeIndex]);
              } else if (e.key === "Escape") {
                e.preventDefault();
                setOpen(false);
              }
            }}
            className="w-full bg-transparent text-sm text-ink placeholder:text-ink-3 focus:outline-none"
          />
          <kbd className="sa-kbd shrink-0">Esc</kbd>
        </div>

        <div className="overflow-y-auto p-2">
          {items.length === 0 ? (
            <div className="py-8 text-center text-xs text-ink-3">No matching commands or threads.</div>
          ) : (
            items.map((item, idx) => {
              const prevGroup = idx > 0 ? items[idx - 1].group : null;
              const selected = idx === activeIndex;
              return (
                <div key={item.id}>
                  {item.group !== prevGroup ? (
                    <div className="px-2.5 pt-2 pb-1 text-[11px] font-medium uppercase tracking-wider text-ink-3">
                      {item.group}
                    </div>
                  ) : null}
                  <button
                    type="button"
                    onMouseEnter={() => setActiveIndex(idx)}
                    onClick={() => execute(item)}
                    className={`flex w-full items-center justify-between gap-3 rounded-lg px-2.5 py-2 text-left transition-colors ${
                      selected ? "bg-nav-active text-ink" : "text-ink hover:bg-nav-hover"
                    }`}
                  >
                    <div className="flex min-w-0 items-center gap-2.5">
                      <span className="shrink-0 text-ink-2">{item.icon}</span>
                      <div className="min-w-0">
                        <div className="truncate text-sm font-medium">{item.label}</div>
                        {item.subtitle ? (
                          <div className="truncate text-xs text-ink-3">{item.subtitle}</div>
                        ) : null}
                      </div>
                    </div>
                    {item.badge ? (
                      <span className="shrink-0 rounded-full bg-warn-soft px-2 py-0.5 text-[11px] font-medium text-warn-ink">
                        {item.badge}
                      </span>
                    ) : null}
                  </button>
                </div>
              );
            })
          )}
        </div>
      </div>
    </dialog>
  );
}
