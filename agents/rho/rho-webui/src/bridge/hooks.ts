import { useCallback, useEffect, useState, useSyncExternalStore } from "react";
import type { Observable } from "../types";

export function useObservable<T>(obs: Observable<T>): T {
  const subscribe = useCallback(
    (onStoreChange: () => void) => obs.subscribe(() => onStoreChange()),
    [obs],
  );
  const getSnapshot = useCallback(() => obs.get(), [obs]);
  return useSyncExternalStore(subscribe, getSnapshot, getSnapshot);
}

export function useRelativeTime(iso?: string | null): string {
  if (!iso) return "";
  const ts = Date.parse(iso);
  if (Number.isNaN(ts)) return "";
  const diffSec = Math.max(0, Math.floor((Date.now() - ts) / 1000));
  if (diffSec < 45) return "just now";
  if (diffSec < 3600) return `${Math.floor(diffSec / 60)}m ago`;
  if (diffSec < 86400) return `${Math.floor(diffSec / 3600)}h ago`;
  return `${Math.floor(diffSec / 86400)}d ago`;
}

export function useKeyboardShortcut(
  handler: (event: KeyboardEvent) => void,
  enabled = true,
): void {
  useEffect(() => {
    if (!enabled) return undefined;
    const listener = (event: KeyboardEvent) => {
      const target = event.target as HTMLElement | null;
      const inEditable =
        target != null &&
        (target.tagName === "INPUT" ||
          target.tagName === "TEXTAREA" ||
          target.tagName === "SELECT" ||
          target.isContentEditable ||
          target.closest("dialog[open]") != null);
      if (inEditable) return;
      handler(event);
    };
    window.addEventListener("keydown", listener);
    return () => window.removeEventListener("keydown", listener);
  }, [handler, enabled]);
}

export function useSuperagentCounts(
  call: <T = Record<string, unknown>>(path: string) => Promise<T>,
  workspaceId: string | null,
): { needsYou: number; skillDrafts: number; refreshCounts: () => Promise<void> } {
  const [needsYou, setNeedsYou] = useState(0);
  const [skillDrafts, setSkillDrafts] = useState(0);

  const refreshCounts = useCallback(async () => {
    if (!workspaceId) return;
    try {
      const res = await call<{ inbox: { counts?: { needs_you?: number; skill_drafts?: number } } }>(
        `/inbox?workspace_public_id=${encodeURIComponent(workspaceId)}`,
      );
      setNeedsYou(res.inbox?.counts?.needs_you ?? 0);
      setSkillDrafts(res.inbox?.counts?.skill_drafts ?? 0);
    } catch {
      // Non-fatal background badge poll
    }
  }, [call, workspaceId]);

  useEffect(() => {
    refreshCounts();
    const timer = setInterval(refreshCounts, 15_000);
    const onRefresh = () => {
      refreshCounts();
    };
    window.addEventListener("rho:superagent-changed", onRefresh);
    return () => {
      clearInterval(timer);
      window.removeEventListener("rho:superagent-changed", onRefresh);
    };
  }, [refreshCounts]);

  return { needsYou, skillDrafts, refreshCounts };
}

export function notifySuperagentChanged(): void {
  window.dispatchEvent(new CustomEvent("rho:superagent-changed"));
}
