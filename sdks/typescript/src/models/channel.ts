export interface ThreadSubscription {
  public_id: string;
  conversation_public_id: string;
  source_key: string;
  thread_key: string;
  mode: string;
  stopped_at: string | null;
  created_at: string;
}

export interface ExternalTrigger {
  public_id: string;
  source_key: string;
  external_id: string;
  thread_key: string | null;
  actor_id: string | null;
  actor_kind: string;
  addressed: boolean;
  disposition: Record<string, unknown>;
  created_at: string;
}

export interface TriggerIngestion {
  outcome: string;
  trigger: ExternalTrigger;
  fanned_out_conversation_public_ids: string[];
  routed_conversation_public_id: string | null;
}

export interface TriggerHandback {
  queued: boolean;
  disposition: Record<string, unknown>;
}

export interface OutboxMessage {
  public_id: string;
  conversation_public_id: string | null;
  channel_key: string;
  thread_key: string;
  purpose: string;
  status: string;
  body: string;
  metadata: Record<string, unknown>;
  attempts_count: number;
  last_error: string | null;
  dropped_reason: string | null;
  next_attempt_at: string | null;
  sent_at: string | null;
  dropped_at: string | null;
  created_at: string;
}
