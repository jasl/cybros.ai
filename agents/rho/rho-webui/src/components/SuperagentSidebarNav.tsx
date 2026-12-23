import { BookOpen, CalendarClock, Inbox, Sparkles } from "lucide-react";
import type { ReactNode } from "react";
import { openPersonalDesk } from "../bridge/actions";
import { useObservable, useSuperagentCounts } from "../bridge/hooks";
import type { ShellBridge } from "../types";

interface NavProps {
  shell: ShellBridge;
  current: string;
  collapsed: boolean;
}

export function SuperagentSidebarNav({ shell, current, collapsed }: NavProps) {
  const wsState = useObservable(shell.workspaces.state);
  const convSelection = useObservable(shell.conversations.selection);
  const convList = useObservable(shell.conversations.list);
  const { needsYou, skillDrafts } = useSuperagentCounts(shell.call, wsState.current);

  const threadRows = convList.rows ?? convList.items ?? [];
  const selectedConv = threadRows.find((c) => c.public_id === convSelection.id);
  const isDeskSelected =
    current === "conversation" &&
    (convSelection.id == null || selectedConv?.metadata?.["rho.surface"] === "personal_desk" || selectedConv?.title === "Personal Desk");

  const knowledgeActive = current === "knowledge" || current === "memory" || current === "skills";

  const rows: Array<{
    key: string;
    label: string;
    href: string;
    active: boolean;
    icon: ReactNode;
    badge?: number;
    badgeTone?: "warn" | "brand";
    onClick: () => void;
  }> = [
    {
      key: "personal_desk",
      label: "Personal Desk",
      href: "/",
      active: isDeskSelected,
      icon: <Sparkles className="h-[17px] w-[17px]" />,
      onClick: () => openPersonalDesk(shell),
    },
    {
      key: "inbox",
      label: "Inbox",
      href: "/panels/inbox",
      active: current === "inbox",
      icon: <Inbox className="h-[17px] w-[17px]" />,
      badge: needsYou > 0 ? needsYou : undefined,
      badgeTone: "warn",
      onClick: () => shell.navigate("inbox"),
    },
    {
      key: "routines",
      label: "Routines",
      href: "/panels/routines",
      active: current === "routines",
      icon: <CalendarClock className="h-[17px] w-[17px]" />,
      onClick: () => shell.navigate("routines"),
    },
    {
      key: "knowledge",
      label: "Knowledge",
      href: "/panels/knowledge",
      active: knowledgeActive,
      icon: <BookOpen className="h-[17px] w-[17px]" />,
      badge: skillDrafts > 0 ? skillDrafts : undefined,
      badgeTone: "brand",
      onClick: () => shell.navigate("knowledge"),
    },
  ];

  return (
    <div className="flex flex-col gap-0.5 py-1">
      {rows.map((row) => (
        <a
          key={row.key}
          href={row.href}
          aria-label={row.label}
          aria-current={row.active ? "page" : undefined}
          data-tip={collapsed ? row.label : undefined}
          onClick={(e) => {
            if ((e.button ?? 0) !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
            e.preventDefault();
            row.onClick();
          }}
          className={`panel-row relative flex items-center gap-2.5 rounded-lg px-2.5 py-1.5 text-[13.5px] font-medium no-underline transition-colors ${
            row.active
              ? "bg-nav-active text-ink"
              : "text-ink-2 hover:bg-nav-hover hover:text-ink"
          } ${collapsed ? "justify-center px-0" : ""}`}
        >
          <span className={`shrink-0 ${row.active ? "text-brand" : "text-ink-2"}`}>{row.icon}</span>
          {!collapsed ? <span className="min-w-0 flex-1 truncate">{row.label}</span> : null}
          {row.badge != null ? (
            collapsed ? (
              <span
                className={`absolute top-1 right-1.5 h-2 w-2 rounded-full ${
                  row.badgeTone === "warn" ? "bg-warn" : "bg-brand"
                }`}
              />
            ) : (
              <span
                className={`shrink-0 rounded-full px-1.5 py-0.2 text-[11px] font-semibold leading-tight ${
                  row.badgeTone === "warn"
                    ? "bg-warn-soft text-warn-ink"
                    : "bg-brand-soft text-brand"
                }`}
              >
                {row.badge}
              </span>
            )
          ) : null}
        </a>
      ))}
    </div>
  );
}
