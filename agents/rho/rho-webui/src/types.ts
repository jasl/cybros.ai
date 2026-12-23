export interface Observable<T> {
  get(): T;
  set?(value: T): void;
  subscribe(listener: (value: T) => void, options?: { immediate?: boolean }): () => void;
}

export interface SlotComponent {
  element: HTMLElement;
  update?(props: Record<string, unknown>): void;
  dispose?(): void;
}

export interface SlotEntry {
  name: string;
  owner: string;
  cell: string;
  priority: number;
  order: number;
  meta: Record<string, unknown>;
  component: (props: Record<string, unknown>) => SlotComponent;
}

export interface SlotsRegistry {
  entries(name: string): SlotEntry[];
  subscribe(name: string, fn: () => void): () => void;
}

export interface WorkspaceSummary {
  public_id: string;
  name: string;
  default?: boolean;
}

export interface ConversationSummary {
  public_id: string;
  workspace_public_id: string;
  title?: string | null;
  status?: string;
  last_activity_at?: string | null;
  archived_at?: string | null;
  metadata?: Record<string, unknown>;
}

export interface ShellBridge {
  t: (key: string) => string;
  signal: AbortSignal;
  slots: SlotsRegistry;
  call: <T = Record<string, unknown>>(
    path: string,
    options?: { method?: string; body?: unknown; signal?: AbortSignal; conversation?: string },
  ) => Promise<T>;
  toast: (text: string, options?: { tone?: "info" | "success" | "warning" | "error" }) => void;
  navigate: (panelKey: string) => void;
  openPlugin: (pluginId: string) => void;
  navigation: Observable<string>;
  router: {
    read(): { panel: string | null; conversation: string | null; workspace: string | null; plugin: string | null; item: string | null };
    push(changes: Record<string, string | null>, options?: { notify?: boolean }): void;
    subscribe(listener: (addr: Record<string, string | null>) => void): () => void;
  };
  workspaces: {
    current(): string | null;
    state: Observable<{ current: string | null; list?: WorkspaceSummary[] }>;
  };
  conversations: {
    selection: Observable<{ id: string | null; workspace: string | null }>;
    list: Observable<{ rows?: ConversationSummary[]; items?: ConversationSummary[]; loading: boolean }>;
    select: (id: string | null, options?: { workspace?: string | null; agent?: string | null; navigate?: boolean }) => void;
    startNew: (options?: { agent?: string | null }) => void;
    refreshList: () => Promise<void>;
  };
  inventory: {
    state: Observable<{ plugins: Array<{ id: string; name?: string; enabled: boolean; active: boolean; readiness?: { ready: boolean } }> }>;
    refresh: () => Promise<void>;
  };
  settings: {
    open: (section?: string, item?: string | null) => void;
  };
}

export type InboxBucket = "needs_you" | "running" | "snoozed" | "done";

export interface InboxItem {
  public_id: string;
  workspace_public_id: string;
  title: string;
  section: InboxBucket;
  reason: "awaiting_human" | "approval_required" | "execution_failed" | "working" | "automation_enabled" | "ready";
  run_status?: string | null;
  run_public_id?: string | null;
  is_personal_desk?: boolean;
  has_automation?: boolean;
  snoozed_until?: string | null;
  last_activity_at?: string | null;
}

export interface InboxData {
  personal_desk?: InboxItem | null;
  counts: {
    needs_you: number;
    running: number;
    snoozed: number;
    done: number;
    skill_drafts: number;
  };
  sections: {
    needs_you: InboxItem[];
    running: InboxItem[];
    snoozed: InboxItem[];
    done: InboxItem[];
  };
}

export interface HeldAsk {
  run_public_id: string;
  conversation_public_id?: string;
  host_public_id?: string;
  task_key: string;
  kind: "ask" | "approval" | "tool_approval" | string;
  prompt?: string;
  tool_name?: string;
  tool_input?: Record<string, unknown>;
  target?: Record<string, unknown>;
  effect_profile?: Record<string, unknown>;
  fields?: Array<{ name: string; label: string; type: string; required?: boolean; options?: string[] }>;
}

export type QuestionForm = (
  ask: HeldAsk,
  options: {
    writable: boolean;
    draft: Record<string, unknown>;
    respond: (body: { answer: Record<string, unknown> }) => Promise<boolean>;
  },
) => { element: HTMLFormElement };

export interface HistoryTurn {
  public_id: string;
  position: number;
  role: "user" | "assistant" | string;
  kind?: string;
  status?: string;
  content?: string | null;
  text?: string | null;
  created_at?: string;
  active_variant?: {
    public_id: string;
    status: string;
    content?: string | null;
  } | null;
}

export type RoutineKind = "time" | "event";
export type RoutineDoes = "act" | "check_in";

export interface RoutineItem {
  kind: RoutineKind;
  public_id: string;
  conversation_public_id?: string;
  name: string;
  what: string;
  starts?: Record<string, unknown>;
  does: RoutineDoes;
  wake?: string;
  accept_mode?: string;
  status: string;
  enabled: boolean;
  lock_version?: number;
  next_run_at?: string | null;
  last_run_at?: string | null;
}

export type GateAcceptMode = "off" | "observe" | "auto";

export interface ChannelSource {
  source_key: string;
  name: string;
  kind: string;
  enabled: boolean;
  target: string;
  accept_mode: GateAcceptMode;
  allowed_senders?: string[];
  allowed_bots?: string[];
}

export interface AttentionPolicy {
  quiet_hours?: {
    enabled?: boolean;
    start?: string;
    end?: string;
    time_zone?: string;
    timezone?: string;
  } | null;
  daily_proactive_limit?: number | null;
  sent_today?: number;
}

export interface ObservationRow {
  recorded_at?: string;
  source_key: string;
  thread_key?: string;
  external_id?: string;
  decision: string;
  reason?: string;
  excerpt?: string;
}

export interface OutboxMessageRow {
  public_id: string;
  channel_key: string;
  thread_key: string;
  purpose: string;
  status: string;
  body: string;
  created_at?: string;
}

export interface ChannelsOverview {
  sources: ChannelSource[];
  attention_policy: AttentionPolicy;
  observations: ObservationRow[];
  outbox_messages: OutboxMessageRow[];
  active_adapters: string[];
  desks?: Record<string, string>;
}

export interface MemoryIndexEntry {
  path: string;
  bytesize: number;
  scope?: string;
  updated_at?: string;
}

export interface MemoryDocument {
  public_id: string;
  path: string;
  content: string;
  lock_version: number;
  bytesize?: number;
  updated_at?: string;
}

export interface SkillDraft {
  revision: string;
  public_id: string;
  name: string;
  scope: "agent" | "workspace";
  description: string;
  content: string;
  conversation_public_id?: string | null;
  workspace_public_id?: string | null;
  created_at: string;
  updated_at: string;
}

export interface SkillSummary {
  public_id: string;
  name: string;
  path: string;
  scope: "agent" | "workspace";
  description?: string | null;
  bytesize?: number;
}

export function assertNever(value: never): never {
  throw new Error(`Unhandled discriminated union member: ${JSON.stringify(value)}`);
}
