require "securerandom"
require "time"
require "tzinfo"
require_relative "store_document"
require_relative "telegram_text"
require_relative "speakers"
require_relative "bot_settings"

module Rho
  # Semantic channel intake, deterministic Gate/Policy (`explicit` vs `inferred`
  # `off | observe | auto`), Personal Desk router resolution, Attention Policy
  # (quiet hours + daily proactive cap), and Outbox lease-claim dispatch over
  # Nexus's native proactive primitives.
  class Channels
    class Error < Rho::Error; end

    NAMESPACE = "rho.channels".freeze
    KEY = "state".freeze
    ACCEPT_MODES = %w[off observe auto].freeze
    PURPOSES = %w[acknowledgement answer attention result].freeze
    SUBSCRIPTION_MODES = %w[active context_only].freeze
    DOES_MODES = %w[act check_in].freeze
    ACTOR_KINDS = %w[human bot system].freeze
    SOURCE_KEY_PATTERN = /\A[a-z0-9][a-z0-9:._-]{0,63}\z/
    HH_MM_PATTERN = /\A(?:[01]\d|2[0-3]):[0-5]\d\z/
    MAX_OBSERVATIONS = 50
    PERSONAL_DESK_SURFACE = "personal_desk".freeze

    @adapters_mutex = Mutex.new
    @adapters = {}

    class << self
      def register_adapter(prefix, &handler)
        raise ArgumentError, "adapter block is required" unless block_given?

        @adapters_mutex.synchronize { @adapters[prefix.to_s] = handler }
      end

      def unregister_adapter(prefix)
        @adapters_mutex.synchronize { @adapters.delete(prefix.to_s) }
      end

      def adapter_for(channel_key)
        key = channel_key.to_s
        @adapters_mutex.synchronize do
          exact = @adapters[key]
          return exact if exact

          prefix_entry = @adapters.find { |prefix, _fn| key == prefix || key.start_with?("#{prefix}:") }
          prefix_entry&.last
        end
      end

      def registered_prefixes
        @adapters_mutex.synchronize { @adapters.keys.sort }
      end
    end

    def initialize(store:, clock: -> { Time.now })
      @document = StoreDocument.new(store: store, namespace: NAMESPACE, key: KEY)
      @clock = clock
    end

    def overview
      state = read_state
      {
        "sources" => state.fetch("sources").values,
        "event_rules" => state.fetch("event_rules"),
        "attention_policy" => state.fetch("attention_policy"),
        "observations" => state.fetch("observations"),
        "desks" => state.fetch("desks"),
        "active_adapters" => self.class.registered_prefixes,
      }
    end

    def sources
      read_state.fetch("sources").values
    end

    def upsert_source(source_key:, name:, kind: "webhook", enabled: true, target: BotSettings::PERSONAL_ID,
                      accept_mode: "observe", allowed_senders: nil, allowed_bots: nil)
      clean_key = String.try_convert(source_key)&.strip.to_s
      raise Error, "source_key must match [a-z0-9][a-z0-9:._-]{0,63}" unless clean_key.match?(SOURCE_KEY_PATTERN)

      clean_name = String.try_convert(name)&.strip.to_s
      raise Error, "source name is required" if clean_name.empty? || clean_name.bytesize > 128

      clean_mode = String.try_convert(accept_mode)&.strip.to_s
      raise Error, "accept_mode must be off, observe or auto" unless ACCEPT_MODES.include?(clean_mode)

      clean_target = String.try_convert(target)&.strip.to_s
      clean_target = BotSettings::PERSONAL_ID if clean_target.empty?

      entry = {
        "source_key" => clean_key,
        "name" => clean_name,
        "kind" => String.try_convert(kind)&.strip.to_s.empty? ? "webhook" : kind.to_s.strip,
        "enabled" => enabled == true,
        "target" => clean_target,
        "accept_mode" => clean_mode,
        "updated_at" => @clock.call.utc.iso8601,
      }
      change_document do |raw|
        state = normalize_state(raw)
        sources = state.fetch("sources")
        previous = sources.fetch(clean_key, {})
        sources[clean_key] = entry.merge(
          "allowed_senders" => Array(allowed_senders || previous["allowed_senders"]).map { |v| v.to_s.strip }.reject(&:empty?).uniq,
          "allowed_bots" => Array(allowed_bots || previous["allowed_bots"]).map { |v| v.to_s.strip }.reject(&:empty?).uniq,
        )
        raw.replace(state)
      end.fetch("sources").fetch(clean_key)
    end

    def remove_source(source_key)
      key = source_key.to_s.strip
      removed = nil
      change_document do |raw|
        state = normalize_state(raw)
        removed = state.fetch("sources").delete(key)
        raise Error, "No channel source #{key}" if removed.nil?

        raw.replace(state)
      end
      removed
    end

    def attention_policy
      read_state.fetch("attention_policy")
    end

    def update_attention_policy(quiet_hours: nil, daily_proactive_limit: nil)
      saved = nil
      change_document do |raw|
        state = normalize_state(raw)
        policy = state.fetch("attention_policy").dup
        if quiet_hours
          qh = quiet_hours.to_h.transform_keys(&:to_s)
          start_at = qh.fetch("start", policy.dig("quiet_hours", "start")).to_s
          end_at = qh.fetch("end", policy.dig("quiet_hours", "end")).to_s
          unless start_at.match?(HH_MM_PATTERN) && end_at.match?(HH_MM_PATTERN)
            raise Error, "quiet_hours start and end must use HH:MM (24-hour)"
          end
          zone = quiet_hours_zone(qh.fetch("time_zone", policy.dig("quiet_hours", "time_zone")).to_s)
          policy["quiet_hours"] = {
            "enabled" => qh.fetch("enabled", policy.dig("quiet_hours", "enabled")) == true,
            "start" => start_at,
            "end" => end_at,
            "time_zone" => zone.identifier,
          }
        end
        unless daily_proactive_limit.nil?
          limit = Integer(daily_proactive_limit, exception: false)
          raise Error, "daily_proactive_limit must be between 1 and 100" unless limit && limit.between?(1, 100)

          policy["daily_proactive_limit"] = limit
        end
        state["attention_policy"] = policy
        saved = policy
        raw.replace(state)
      end
      saved
    end

    def event_rules
      read_state.fetch("event_rules")
    end

    def create_event_routine(name:, source_key:, instructions:, pattern: nil, does: "act", enabled: true)
      row = validate_event_rule(name: name, source_key: source_key, instructions: instructions,
        pattern: pattern, does: does, enabled: enabled)
      id = SecureRandom.uuid_v7
      now = @clock.call.utc.iso8601
      entry = row.merge("public_id" => id, "created_at" => now, "updated_at" => now)
      change_document do |raw|
        state = normalize_state(raw)
        state.fetch("event_rules") << entry
        raw.replace(state)
      end
      entry
    end

    def update_event_routine(public_id, name: nil, source_key: nil, instructions: nil, pattern: :keep, does: nil, enabled: nil)
      id = public_id.to_s
      updated = nil
      change_document do |raw|
        state = normalize_state(raw)
        existing = state.fetch("event_rules").find { |r| r.fetch("public_id") == id }
        raise Error, "No event routine with public id #{id}" if existing.nil?

        validated = validate_event_rule(
          name: name.nil? ? existing.fetch("name") : name,
          source_key: source_key.nil? ? existing.fetch("source_key") : source_key,
          instructions: instructions.nil? ? existing.fetch("instructions") : instructions,
          pattern: pattern == :keep ? existing["pattern"] : pattern,
          does: does.nil? ? existing.fetch("does") : does,
          enabled: enabled.nil? ? existing.fetch("enabled") : enabled,
        )
        existing.merge!(validated, "updated_at" => @clock.call.utc.iso8601)
        updated = existing.dup
        raw.replace(state)
      end
      updated
    end

    def remove_event_routine(public_id)
      id = public_id.to_s
      removed = nil
      change_document do |raw|
        state = normalize_state(raw)
        rules = state.fetch("event_rules")
        removed = rules.find { |r| r.fetch("public_id") == id }
        raise Error, "No event routine with public id #{id}" if removed.nil?

        rules.delete(removed)
        raw.replace(state)
      end
      removed
    end

    # Ensure the workspace's canonical Personal Desk / Router conversation exists
    # and remains unarchived so WebUI, Personal Reach IM, and Triggers share one desk.
    def ensure_personal_desk(client:, workspace_public_id:, default_runner_executor_public_id: nil, owner_speaker_public_id: nil, current_id: nil)
      ws_id = workspace_public_id.to_s
      raise Error, "workspace_public_id is required" if ws_id.empty?

      desired_memory = Speakers.memory_context(audience: "owner", speaker_public_id: owner_speaker_public_id)
      workspace = client.workspace(ws_id)
      state = read_state
      existing_id = current_id || state.dig("desks", ws_id)
      if existing_id
        begin
          conv_door = workspace.conversation(existing_id)
          conv = conv_door.fetch
          unless conv.archived?
            if owner_speaker_public_id && conv.memory_context != desired_memory
              conv = conv_door.set_memory_context(memory_context: desired_memory)
            end
            select_personal_desk(conv) if state.dig("desks", ws_id) != existing_id
            return conv
          end
        rescue CybrosAgent::Api::NotFound
          nil
        end
      end

      created = workspace.conversations.create(
        idempotency_key: "personal-desk:#{ws_id}:#{existing_id || "initial"}",
        title: "Personal Desk",
        metadata: {
          "rho.surface" => PERSONAL_DESK_SURFACE,
          BotSettings::CONVERSATION_METADATA_KEY => BotSettings::PERSONAL_ID,
        },
        default_runner_executor_public_id: default_runner_executor_public_id,
        memory_context: desired_memory,
      ).conversation

      select_personal_desk(created)
      created
    end

    def select_personal_desk(conversation)
      change_document do |raw|
        next_state = normalize_state(raw)
        next_state["desks"][conversation.workspace_public_id] = conversation.public_id
        raw.replace(next_state)
      end
    end

    # Deterministic Gate + Nexus ExternalTrigger intake:
    # - Message text never alters permissions.
    # - Subscribed Ticket conversations always receive fan-out on matching threads.
    # - Unowned `inferred` candidates in `observe` mode log `would_accept` without waking the router.
    def ingest(client:, workspace_public_id:, source_key:, external_id:, thread_key:, text:,
               actor_id: nil, actor_kind: "human", addressed: false, delivery_mode: nil,
               payload: {}, model: nil)
      clean_source = source_key.to_s.strip
      clean_ext = external_id.to_s.strip
      clean_thread = thread_key.to_s.strip
      clean_text = text.to_s
      clean_kind = actor_kind.to_s.strip
      clean_kind = "human" if clean_kind.empty?
      if clean_source.empty? || clean_ext.empty? || clean_thread.empty? || clean_text.strip.empty?
        raise Error, "source_key, external_id, thread_key and non-empty text are required"
      end
      raise Error, "actor_kind must be human, bot or system" unless ACTOR_KINDS.include?(clean_kind)

      state = read_state
      source = state.fetch("sources")[clean_source] || default_source(clean_source)
      unless source.fetch("enabled")
        return { "outcome" => "disabled", "source_key" => clean_source }
      end

      gate = evaluate_gate(source: source, state: state, actor_id: actor_id, actor_kind: clean_kind,
        addressed: addressed == true, text: clean_text, thread_key: clean_thread)

      workspace = client.workspace(workspace_public_id)
      if gate.fetch(:decision) == "observe"
        observation = record_observation(
          source_key: clean_source, external_id: clean_ext, thread_key: clean_thread,
          decision: "would_accept", rules: gate.fetch(:matched_rules).map { |r| r.fetch("name") },
          preview: clean_text.slice(0, 180),
        )
        # Deliver context fan-out to already subscribed Tickets without waking the Router.
        fanned = workspace.triggers.create(
          source_key: clean_source, external_id: clean_ext, thread_key: clean_thread,
          text: clean_text, actor_id: actor_id, actor_kind: clean_kind,
          addressed: false, payload: payload,
        )
        remember_trigger(workspace_public_id, fanned.trigger) if fanned.fanned_out_conversation_public_ids.any?
        return {
          "outcome" => "observed",
          "observation" => observation,
          "trigger" => fanned.trigger.to_h,
          "fanned_out_conversation_public_ids" => fanned.fanned_out_conversation_public_ids,
        }
      end

      if gate.fetch(:decision) == "filtered"
        # Subscribed threads still receive passive/follow-up fan-out with router omitted.
        fanned = workspace.triggers.create(
          source_key: clean_source, external_id: clean_ext, thread_key: clean_thread,
          text: clean_text, actor_id: actor_id, actor_kind: clean_kind,
          addressed: false, payload: payload,
        )
        remember_trigger(workspace_public_id, fanned.trigger) if fanned.fanned_out_conversation_public_ids.any?
        return {
          "outcome" => fanned.fanned_out_conversation_public_ids.empty? ? "filtered" : "fanned_out",
          "trigger" => fanned.trigger.to_h,
          "fanned_out_conversation_public_ids" => fanned.fanned_out_conversation_public_ids,
        }
      end

      router = yield source.fetch("target")
      routed_text = decorate_trigger_text(clean_text, clean_source, clean_thread, clean_ext, gate)
      ingested = workspace.triggers.create(
        source_key: clean_source,
        external_id: clean_ext,
        thread_key: clean_thread,
        text: routed_text,
        actor_id: actor_id,
        actor_kind: clean_kind,
        addressed: true,
        delivery_mode: delivery_mode,
        router_conversation_public_id: router.public_id,
        model: model,
        payload: payload,
      )
      remember_trigger(workspace_public_id, ingested.trigger)
      {
        "outcome" => ingested.outcome,
        "strength" => gate.fetch(:strength),
        "trigger" => ingested.trigger.to_h,
        "fanned_out_conversation_public_ids" => ingested.fanned_out_conversation_public_ids,
        "routed_conversation_public_id" => ingested.routed_conversation_public_id,
      }
    end

    def resolve_trigger_public_id(workspace_public_id:, trigger_public_id: nil, source_key: nil, thread_key: nil, external_id: nil)
      candidate = trigger_public_id.to_s.strip
      return candidate if candidate.match?(/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i)

      source = source_key.to_s.strip
      thread = thread_key.to_s.strip
      external = external_id.to_s.strip
      external = candidate if external.empty? && candidate != "latest"
      recent = read_state.fetch("recent_triggers").select do |row|
        row["workspace_public_id"] == workspace_public_id &&
          (source.empty? || row.fetch("source_key") == source) &&
          (thread.empty? || row.fetch("thread_key") == thread)
      end

      if !external.empty?
        matches = recent.select { |row| row.fetch("external_id") == external }
        matches.first.fetch("trigger_public_id") if matches.one?
      elsif candidate == "latest" || (!source.empty? && !thread.empty?)
        recent.first&.fetch("trigger_public_id")
      end
    end

    # Enqueue a 4-purpose reply onto Nexus's durable Outbox, honoring quiet hours
    # and daily proactive notification limits for unsolicited updates.
    def enqueue_reply(client:, workspace_public_id:, channel_key:, thread_key:, body:,
                      purpose: "result", conversation_public_id: nil, proactive: false,
                      metadata: {}, idempotency_key: SecureRandom.uuid)
      clean_purpose = purpose.to_s.strip
      raise Error, "purpose must be acknowledgement, answer, attention or result" unless PURPOSES.include?(clean_purpose)

      clean_body = body.to_s.strip
      raise Error, "reply body is required" if clean_body.empty?

      channel = channel_key.to_s.strip
      if channel.split(":", 2).first == "telegram" && TelegramText.units(clean_body) > TelegramText::LIMIT
        raise Error, "Split Telegram replies into messages of at most #{TelegramText::LIMIT} UTF-16 units each"
      end

      if proactive && %w[acknowledgement result].include?(clean_purpose)
        refusal = check_proactive_budget
        return { "queued" => false, "suppressed_reason" => refusal } if refusal
      end

      created = client.workspace(workspace_public_id).outbox_messages.create(
        channel_key: channel,
        thread_key: thread_key.to_s.strip,
        body: clean_body,
        purpose: clean_purpose,
        conversation_public_id: conversation_public_id,
        metadata: metadata.to_h,
        idempotency_key: idempotency_key,
      )
      record_proactive_send if proactive && !created.replayed?
      { "queued" => true, "replayed" => created.replayed?, "outbox_message" => created.outbox_message.to_h }
    end

    # Lease-claim due Outbox rows and dispatch through registered native adapters.
    # An ambiguous external send requires reconciliation before another delivery.
    def drain_outbox(client:, workspace_public_id:, channel_key: nil, limit: 20, lease_seconds: 30)
      outbox = client.workspace(workspace_public_id).outbox_messages
      claimed = if channel_key
        outbox.claim(channel_key: channel_key, limit: limit, lease_seconds: lease_seconds)
      else
        outbox.claim(limit: limit, lease_seconds: lease_seconds)
      end

      return [] if claimed.empty?

      # A terminal settlement is safe to repeat if its acknowledgement was lost.
      receipts = (@document.read || {}).fetch("outbox_attempts", {})
      receipts.each do |id, receipt|
        next unless receipt["settlement"] && receipt.fetch("workspace") == workspace_public_id
        next if claimed.any? { |message| message.public_id == id }

        begin
          settle_outbox_receipt(outbox, id, receipt)
        rescue CybrosAgent::Api::NotFound, CybrosAgent::Api::Forbidden
          # A conversation can become private while an external send is in flight.
          next
        end
      end

      claimed.map do |message|
        adapter = self.class.adapter_for(message.channel_key)
        next({ "public_id" => message.public_id, "outcome" => "no_adapter" }) unless adapter

        deliver_outbox(outbox, message, adapter, workspace_public_id)
      end
    end

    private

      def deliver_outbox(outbox, message, adapter, workspace_public_id)
        id = message.public_id
        attempt = { "token" => SecureRandom.uuid, "workspace" => workspace_public_id }
        saved = change_document { |doc| (doc["outbox_attempts"] ||= {})[id] ||= attempt }
        held = saved.fetch("outbox_attempts").fetch(id)
        return settle_outbox_receipt(outbox, id, held) if held["settlement"]

        # A reclaimed in-flight POST may have reached the external service.
        verdict = held == attempt ? adapter.call(message) : :uncertain
        case verdict
        in [:failed, error]
          # Only a definite rejection releases the guard for another attempt.
          forget_outbox_attempt(id, held)
          outbox.settle(id, action: "failed", error: error.to_s)
          return { "public_id" => id, "outcome" => "failed", "error" => error.to_s }
        in :sent | [:sent, _] then settlement = { "action" => "sent" }
        in [:dropped, reason] then settlement = { "action" => "dropped", "reason" => reason.to_s }
        in :dropped then settlement = { "action" => "dropped", "reason" => "channel_gone" }
        in :uncertain then settlement = { "action" => "dropped", "reason" => "delivery_uncertain" }
        end

        final = held.merge("settlement" => settlement)
        saved = change_document do |doc|
          attempts = doc.fetch("outbox_attempts")
          attempts[id] = final if attempts[id] == held
        end
        receipt = saved.fetch("outbox_attempts")[id]
        unless receipt && receipt.fetch("token") == held.fetch("token") && receipt["settlement"]
          return { "public_id" => id, "outcome" => "superseded" }
        end

        settle_outbox_receipt(outbox, id, receipt)
      end

      def settle_outbox_receipt(outbox, id, receipt)
        settlement = receipt.fetch("settlement")
        outbox.settle(id, **settlement.transform_keys(&:to_sym))
        forget_outbox_attempt(id, receipt)
        return { "public_id" => id, "outcome" => "uncertain" } if settlement["reason"] == "delivery_uncertain"

        { "public_id" => id, "outcome" => settlement.fetch("action"), "reason" => settlement["reason"] }.compact
      end

      def default_source(source_key)
        {
          "source_key" => source_key,
          "name" => source_key,
          "kind" => source_key.start_with?("telegram") ? "telegram" : "webhook",
          "enabled" => true,
          "target" => BotSettings::PERSONAL_ID,
          "accept_mode" => "observe",
          "allowed_senders" => [],
          "allowed_bots" => [],
        }
      end

      def evaluate_gate(source:, state:, actor_id:, actor_kind:, addressed:, text:, thread_key:)
        senders = source.fetch("allowed_senders")
        bots = source.fetch("allowed_bots")
        sender_allowed = senders.empty? || (!actor_id.to_s.empty? && senders.include?(actor_id.to_s))

        if actor_kind == "human" && addressed && sender_allowed
          return { decision: "accept", strength: "explicit", matched_rules: [] }
        end

        mode = source.fetch("accept_mode")
        return { decision: "filtered", strength: "none", matched_rules: [] } if mode == "off"

        if actor_kind == "bot" && !bots.empty? && !bots.include?(actor_id.to_s)
          return { decision: "filtered", strength: "none", matched_rules: [] }
        end

        matching = state.fetch("event_rules").select do |rule|
          rule.fetch("enabled") &&
            (rule.fetch("source_key") == "*" || rule.fetch("source_key") == source.fetch("source_key")) &&
            rule_matches?(rule["pattern"], text, thread_key)
        end
        return { decision: "filtered", strength: "none", matched_rules: [] } if matching.empty?

        if mode == "observe"
          { decision: "observe", strength: "inferred", matched_rules: matching }
        else
          { decision: "accept", strength: "inferred", matched_rules: matching }
        end
      end

      def rule_matches?(pattern, text, thread_key)
        return true if pattern.to_s.strip.empty?

        needle = pattern.to_s.downcase
        text.downcase.include?(needle) || thread_key.downcase.include?(needle)
      end

      def decorate_trigger_text(text, source_key, thread_key, external_id, gate)
        header = "[Source: #{source_key} · Thread: #{thread_key} · ExternalID: #{external_id} · Strength: #{gate.fetch(:strength)}]"
        rules = gate.fetch(:matched_rules)
        if rules.empty?
          "#{header}\n#{text}"
        else
          directives = rules.map do |r|
            mode_note = r.fetch("does") == "check_in" ? "(Check-in only: stay silent unless action is needed)" : "(Act within approvals)"
            "- Rule #{r.fetch("name")} #{mode_note}: #{r.fetch("instructions")}"
          end.join("\n")
          "#{header}\nMatched proactive rules:\n#{directives}\n\n#{text}"
        end
      end

      def record_observation(source_key:, external_id:, thread_key:, decision:, rules:, preview:)
        entry = {
          "public_id" => SecureRandom.uuid_v7,
          "source_key" => source_key,
          "external_id" => external_id,
          "thread_key" => thread_key,
          "decision" => decision,
          "matched_rules" => rules,
          "preview" => preview,
          "observed_at" => @clock.call.utc.iso8601,
        }
        change_document do |raw|
          state = normalize_state(raw)
          list = [entry, *state.fetch("observations")].first(MAX_OBSERVATIONS)
          state["observations"] = list
          raw.replace(state)
        end
        entry
      end

      def check_proactive_budget
        state = read_state
        policy = state.fetch("attention_policy")
        now = @clock.call.utc
        qh = policy.fetch("quiet_hours")
        if qh.fetch("enabled")
          local = quiet_hours_zone(qh.fetch("time_zone")).to_local(now)
          return "quiet_hours" if within_quiet_hours?(local, qh.fetch("start"), qh.fetch("end"))
        end

        today = now.strftime("%Y-%m-%d")
        counter = state.fetch("proactive_counter")
        sent_today = counter["date"] == today ? counter.fetch("count", 0) : 0
        "daily_limit_exceeded" if sent_today >= policy.fetch("daily_proactive_limit")
      end

      def record_proactive_send
        today = @clock.call.utc.strftime("%Y-%m-%d")
        change_document do |raw|
          state = normalize_state(raw)
          counter = state.fetch("proactive_counter")
          count = counter["date"] == today ? counter.fetch("count", 0) + 1 : 1
          state["proactive_counter"] = { "date" => today, "count" => count }
          raw.replace(state)
        end
      end

      def quiet_hours_zone(identifier)
        TZInfo::Timezone.get(identifier)
      rescue TZInfo::InvalidTimezoneIdentifier
        raise Error, "quiet_hours time_zone must be an IANA time zone"
      end

      def within_quiet_hours?(time, start_hhmm, end_hhmm)
        current = time.strftime("%H:%M")
        if start_hhmm <= end_hhmm
          current >= start_hhmm && current < end_hhmm
        else
          current >= start_hhmm || current < end_hhmm
        end
      end

      def validate_event_rule(name:, source_key:, instructions:, pattern:, does:, enabled:)
        clean_name = String.try_convert(name)&.strip.to_s
        raise Error, "routine name is required (max 128 bytes)" if clean_name.empty? || clean_name.bytesize > 128

        clean_source = String.try_convert(source_key)&.strip.to_s
        unless clean_source == "*" || clean_source.match?(SOURCE_KEY_PATTERN)
          raise Error, "source_key must be * or a valid source identifier"
        end

        clean_inst = String.try_convert(instructions)&.strip.to_s
        raise Error, "instructions are required (max 8192 bytes)" if clean_inst.empty? || clean_inst.bytesize > 8192

        clean_does = String.try_convert(does)&.strip.to_s
        raise Error, "does must be act or check_in" unless DOES_MODES.include?(clean_does)

        clean_pattern = String.try_convert(pattern)&.strip.to_s
        {
          "name" => clean_name,
          "source_key" => clean_source,
          "pattern" => (clean_pattern unless clean_pattern.empty?),
          "instructions" => clean_inst,
          "does" => clean_does,
          "enabled" => enabled == true,
        }.compact
      end

      def remember_trigger(workspace_public_id, trigger)
        entry = {
          "workspace_public_id" => workspace_public_id,
          "source_key" => trigger.source_key,
          "thread_key" => trigger.thread_key,
          "external_id" => trigger.external_id,
          "trigger_public_id" => trigger.public_id,
        }
        change_document do |raw|
          state = normalize_state(raw)
          state["recent_triggers"] = [entry, *state.fetch("recent_triggers")].uniq { |r| r["trigger_public_id"] }.first(MAX_OBSERVATIONS)
          raw.replace(state)
        end
      end

      def forget_outbox_attempt(public_id, receipt)
        change_document do |document|
          attempts = document.fetch("outbox_attempts", {})
          attempts.delete(public_id) if attempts[public_id] == receipt
        end
      end

      def read_state
        normalize_state(@document.read || {})
      end

      def change_document(&block)
        attempts = 0
        begin
          attempts += 1
          @document.change(&block)
        rescue CybrosAgent::Api::Conflict
          retry if attempts < 8
          raise
        end
      end

      def normalize_state(raw)
        sources_raw = raw["sources"].to_h
        attention = raw["attention_policy"].to_h
        qh = attention["quiet_hours"].to_h
        {
          "sources" => sources_raw.transform_values(&:dup),
          "outbox_attempts" => raw["outbox_attempts"].to_h.dup,
          "event_rules" => Array(raw["event_rules"]).map(&:dup),
          "observations" => Array(raw["observations"]).map(&:dup),
          "recent_triggers" => Array(raw["recent_triggers"]).map(&:dup),
          "desks" => raw["desks"].to_h.dup,
          "proactive_counter" => raw["proactive_counter"].to_h.dup,
          "attention_policy" => {
            "quiet_hours" => {
              "enabled" => qh.fetch("enabled", false) == true,
              "start" => qh.fetch("start", "22:00").to_s,
              "end" => qh.fetch("end", "08:00").to_s,
              "time_zone" => qh.fetch("time_zone", "UTC").to_s,
            },
            "daily_proactive_limit" => Integer(attention.fetch("daily_proactive_limit", 10), exception: false) || 10,
          },
        }
      end
  end
end
