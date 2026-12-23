import type { Reader } from "../schemas.js";

export const channelSchemas: Record<string, Record<string, Reader>> = {
  ThreadSubscription: { public_id: ['string'], conversation_public_id: ['string'], source_key: ['string'], thread_key: ['string'], mode: ['string'], stopped_at: ['nullable_string'], created_at: ['string'] },
  ExternalTrigger: { public_id: ['string'], source_key: ['string'], external_id: ['string'], thread_key: ['nullable_string'], actor_id: ['nullable_string'], actor_kind: ['string'], addressed: ['boolean'], disposition: ['json_object_or_empty'], created_at: ['string'] },
  TriggerIngestion: { outcome: ['string'], trigger: ['shape', 'ExternalTrigger'], fanned_out_conversation_public_ids: ['string_list'], routed_conversation_public_id: ['nullable_string'] },
  TriggerHandback: { queued: ['boolean'], disposition: ['json_object_or_empty'] },
  OutboxMessage: { public_id: ['string'], conversation_public_id: ['nullable_string'], channel_key: ['string'], thread_key: ['string'], purpose: ['string'], status: ['string'], body: ['string'], metadata: ['json_object_or_empty'], attempts_count: ['integer'], last_error: ['nullable_string'], dropped_reason: ['nullable_string'], next_attempt_at: ['nullable_string'], sent_at: ['nullable_string'], dropped_at: ['nullable_string'], created_at: ['string'] },
};
