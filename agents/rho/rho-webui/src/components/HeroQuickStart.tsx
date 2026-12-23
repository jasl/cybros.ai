import { ArrowRight, BookOpen, CalendarClock, Inbox, Sparkles, Wrench } from "lucide-react";
import { useEffect, useState } from "react";
import { openKnowledgeTab, openPersonalDesk } from "../bridge/actions";
import { useObservable } from "../bridge/hooks";
import type { ShellBridge } from "../types";

export function HeroQuickStart({
  shell,
  onPrefill,
}: {
  shell: ShellBridge;
  onPrefill: (prompt: string) => void;
}) {
  const wsState = useObservable(shell.workspaces.state);
  const [hasDesk, setHasDesk] = useState(false);
  const [needsYou, setNeedsYou] = useState(0);

  useEffect(() => {
    const ws = wsState.current;
    if (!ws) return;
    let cancelled = false;
    shell
      .call<{ inbox?: { personal_desk?: unknown; counts?: { needs_you?: number } } }>(
        `/inbox?workspace_public_id=${encodeURIComponent(ws)}`,
      )
      .then((res) => {
        if (cancelled) return;
        setHasDesk(Boolean(res.inbox?.personal_desk));
        setNeedsYou(res.inbox?.counts?.needs_you ?? 0);
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [shell, wsState.current]);

  const starters = [
    {
      label: "Morning commitment check",
      prompt: "Create a silent daily 09:00 check-in routine to inspect my commitments and alert me only if something expires within 48 hours.",
      icon: <CalendarClock className="h-3.5 w-3.5 text-brand" />,
    },
    {
      label: "Recall my preferences",
      prompt: "Summarize what you currently have in speaker/ and agent/ memory about my preferences and active projects.",
      icon: <BookOpen className="h-3.5 w-3.5 text-brand" />,
    },
    {
      label: "Propose a reusable skill",
      prompt: "Draft a personal skill using propose_skill for preparing concise weekly status briefs.",
      icon: <Wrench className="h-3.5 w-3.5 text-brand" />,
    },
  ];

  return (
    <div className="mt-3 flex flex-col gap-2.5 text-left">
      <div className="flex flex-wrap items-center justify-between gap-2">
        {hasDesk ? (
          <button
            type="button"
            onClick={() => openPersonalDesk(shell)}
            className="inline-flex items-center gap-1.5 rounded-full border border-brand/35 bg-brand-soft/50 px-3 py-1 text-xs font-medium text-brand transition-colors hover:bg-brand-soft"
          >
            <Sparkles className="h-3.5 w-3.5" />
            Continue on Personal Desk
            <ArrowRight className="h-3 w-3" />
          </button>
        ) : (
          <span className="text-[11.5px] text-ink-3">
            Quick questions run inline; multi-step work runs quietly in your Inbox.
          </span>
        )}

        {needsYou > 0 ? (
          <button
            type="button"
            onClick={() => shell.navigate("inbox")}
            className="inline-flex items-center gap-1.5 rounded-full bg-warn-soft px-2.5 py-1 text-xs font-medium text-warn-ink hover:opacity-90"
          >
            <Inbox className="h-3.5 w-3.5" />
            {needsYou} item{needsYou === 1 ? "" : "s"} waiting in Inbox
          </button>
        ) : (
          <button
            type="button"
            onClick={() => openKnowledgeTab(shell, "memory")}
            className="inline-flex items-center gap-1 text-[11.5px] text-ink-3 hover:text-ink"
          >
            Browse Knowledge <ArrowRight className="h-3 w-3" />
          </button>
        )}
      </div>

      <div className="grid grid-cols-1 gap-2 sm:grid-cols-3">
        {starters.map((item) => (
          <button
            key={item.label}
            type="button"
            onClick={() => onPrefill(item.prompt)}
            className="flex items-start gap-2 rounded-xl border border-line bg-surface/75 p-2.5 text-left transition-colors hover:border-stroke hover:bg-surface"
          >
            <span className="mt-0.5 shrink-0">{item.icon}</span>
            <span className="text-xs font-medium text-ink-2 leading-snug">{item.label}</span>
          </button>
        ))}
      </div>
    </div>
  );
}
