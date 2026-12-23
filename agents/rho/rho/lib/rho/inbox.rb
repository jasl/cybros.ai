require "time"
require_relative "store_document"
require_relative "channels"
require_relative "skill_drafts"

module Rho
  # Whose-Turn Task Inbox (`needs_you`, `running`, `snoozed`, `done`):
  # - `needs_you`: held on an ask / tool approval, failed
  #   execution, or completed task with unread deliverable.
  # - `running`: active execution or standing schedule/subscription with nothing unread.
  # - `snoozed`: deferred until `until_at` (or `"indefinite"`) unless new activity arrived after `snoozed_at`.
  # - `done`: archived conversations. Completing a conversation that still owns an
  #   active schedule marks its current output read without archiving its workspace.
  class Inbox
    class Error < Rho::Error; end

    NAMESPACE = "rho.inbox".freeze
    INDEFINITE = "indefinite".freeze

    def initialize(store:, clock: -> { Time.now })
      @store = store
      @clock = clock
    end

    def partition(client:, workspace_public_id:, active_runs: {}, desk_public_id: nil)
      ws = client.workspace(workspace_public_id)
      state = read_workspace_state(workspace_public_id)
      active_page = ws.conversations.list(limit: 100).items
      archived_page = ws.conversations.archived(limit: 40).items
      schedules = ws.schedules.list(status: "active", limit: 100)
      scheduled_conv_ids = schedules.items.map(&:conversation_public_id).to_set

      sections = { "needs_you" => [], "running" => [], "snoozed" => [], "done" => [] }
      desk_row = nil
      now = @clock.call.utc

      attention = attention_runs(ws, active_page)
      active_page.each do |conv|
        next if conv.side? || conv.subagent?

        meta = state.fetch(conv.public_id, {})
        run = attention[conv.public_id] || active_runs[conv.public_id]
        has_live_sub = active_page.length <= 40 && ws.conversation(conv.public_id).thread_subscriptions.list.any? { |sub| sub.stopped_at.nil? }
        has_automation = has_live_sub || scheduled_conv_ids.include?(conv.public_id) ||
          (!schedules.next_after.nil? && active_schedule?(ws.conversation(conv.public_id)))
        item = project_item(conv, meta: meta, run: run, has_automation: has_automation, is_desk: conv.public_id == desk_public_id)
        desk_row = item if conv.public_id == desk_public_id

        section = classify(conv: conv, meta: meta, reason: item.fetch("reason"), has_automation: has_automation, is_desk: conv.public_id == desk_public_id, now: now)
        sections[section] << item if section
      end

      sections["snoozed"].sort_by! { |row| row.fetch("snoozed_until") == INDEFINITE ? "9999-12-31T23:59:59Z" : row.fetch("snoozed_until") }
      archived_page.each do |conv|
        next if conv.side? || conv.subagent?

        sections["done"] << project_item(conv, meta: state.fetch(conv.public_id, {}), run: nil, has_automation: false, is_desk: false).merge("section" => "done")
      end

      draft_count = SkillDrafts.new(store: @store, clock: @clock).list.length
      {
        "personal_desk" => desk_row,
        "sections" => sections,
        "counts" => sections.transform_values(&:length).merge("skill_drafts" => draft_count),
      }
    end

    def snooze(workspace_public_id:, conversation_public_id:, until_at:)
      conv_id = required_id(conversation_public_id, "conversation_public_id")
      now_iso = @clock.call.utc.iso8601
      target = normalize_until(until_at)
      mutate_entry(workspace_public_id, conv_id) do |entry|
        if target.nil?
          entry.delete("snoozed_until")
          entry.delete("snoozed_at")
        else
          entry["snoozed_until"] = target
          entry["snoozed_at"] = now_iso
        end
      end
    end

    def mark_read(workspace_public_id:, conversation_public_id:, activity_at: nil)
      conv_id = required_id(conversation_public_id, "conversation_public_id")
      stamp = activity_at || @clock.call.utc.iso8601
      mutate_entry(workspace_public_id, conv_id) do |entry|
        entry["read_at"] = stamp
      end
    end

    # Completing an automated conversation marks this round read and returns it
    # to `running` without archiving or tearing down its workspace; ordinary
    # conversations archive cleanly.
    def complete(client:, workspace_public_id:, conversation_public_id:)
      conv_id = required_id(conversation_public_id, "conversation_public_id")
      ws = client.workspace(workspace_public_id)
      conv_door = ws.conversation(conv_id)
      conv = conv_door.fetch
      if conv.metadata["rho.surface"] == Channels::PERSONAL_DESK_SURFACE
        entry = mark_read(workspace_public_id: workspace_public_id, conversation_public_id: conv_id, activity_at: conv.last_activity_at || @clock.call.utc.iso8601)
        return { "outcome" => "marked_read", "conversation_public_id" => conv_id, "inbox_entry" => entry }
      end

      has_live_schedule = active_schedule?(conv_door)
      has_live_sub = conv_door.thread_subscriptions.list.any? { |sub| sub.stopped_at.nil? }
      if has_live_schedule || has_live_sub
        entry = mutate_entry(workspace_public_id, conv_id) do |row|
          row["read_at"] = conv.last_activity_at || @clock.call.utc.iso8601
          row.delete("snoozed_until")
          row.delete("snoozed_at")
        end
        { "outcome" => "returned_to_running", "conversation_public_id" => conv_id, "inbox_entry" => entry }
      else
        mutate_entry(workspace_public_id, conv_id) do |row|
          row.delete("snoozed_until")
          row.delete("snoozed_at")
        end
        archived = conv_door.archive
        { "outcome" => "archived", "conversation_public_id" => archived.public_id }
      end
    end

    private

      def active_schedule?(conversation)
        conversation.schedules.list(status: "active", limit: 1).items.any?
      end

      # Read standing holds from the workspace even after this daemon restarts.
      # The inbox has one row per conversation; surface its newest held run.
      def attention_runs(ws, conversations)
        remaining = conversations.reject { |conv| conv.side? || conv.subagent? }.map(&:public_id).to_set
        result = {}
        after = nil
        until remaining.empty?
          page = ws.runs.list(kind: "conversation", attention: "any", order: "desc", limit: 100, after: after)
          page.items.each do |run|
            id = run.turn.conversation_public_id
            if remaining.delete?(id)
              result[id] = { "run_public_id" => run.public_id, "status" => run.status, "attention" => run.attention.reason }
            end
          end
          after = page.next_after
          break unless after
        end
        result
      end

      def classify(conv:, meta:, reason:, has_automation:, is_desk:, now:)
        activity_at = parse_time(conv.last_activity_at || conv.created_at)
        read_at = parse_time(meta["read_at"])
        unread = activity_at && (read_at.nil? || activity_at > read_at)

        snoozed_until = meta["snoozed_until"]
        snoozed_at = parse_time(meta["snoozed_at"])
        if snoozed_until && !(activity_at && snoozed_at && activity_at > snoozed_at)
          if snoozed_until == INDEFINITE
            return "snoozed"
          end
          due = parse_time(snoozed_until)
          return "snoozed" if due && due > now
        end

        return "needs_you" if %w[awaiting_human approval_required execution_failed].include?(reason)
        return "running" if reason == "working"

        if is_desk
          return unread ? "needs_you" : nil
        end

        if has_automation
          return unread ? "needs_you" : "running"
        end

        "needs_you"
      end

      def project_item(conv, meta:, run:, has_automation:, is_desk:)
        status = run&.fetch("status", nil).to_s
        attention = run&.fetch("attention", nil)
        reason = if %w[awaiting_human approval_required].include?(attention)
          attention
        elsif status == "needs_attention" || run&.fetch("turn_status", nil) == "failed"
          "execution_failed"
        elsif %w[running pending paused canceling].include?(status) || conv.busy?
          "working"
        elsif has_automation
          "automation_enabled"
        else
          "ready"
        end
        {
          "public_id" => conv.public_id,
          "workspace_public_id" => conv.workspace_public_id,
          "title" => conv.title || (is_desk ? "Personal Desk" : "Untitled task"),
          "is_personal_desk" => is_desk,
          "has_automation" => has_automation,
          "run_public_id" => run&.fetch("run_public_id", nil),
          "run_status" => (status unless status.empty?),
          "reason" => reason,
          "last_activity_at" => conv.last_activity_at || conv.created_at,
          "snoozed_until" => meta["snoozed_until"],
          "read_at" => meta["read_at"],
        }.compact
      end

      def normalize_until(until_at)
        return nil if until_at.nil? || until_at.to_s.strip.empty?
        return INDEFINITE if until_at.to_s.strip == INDEFINITE

        parsed = Time.iso8601(until_at.to_s.strip).utc
        raise Error, "snooze time must be in the future" if parsed <= @clock.call.utc

        parsed.iso8601
      rescue ArgumentError
        raise Error, "until_at must be an ISO-8601 timestamp, 'indefinite', or null"
      end

      def parse_time(value)
        return nil if value.to_s.empty?

        Time.iso8601(value.to_s)
      rescue ArgumentError
        nil
      end

      def required_id(value, name)
        clean = value.to_s.strip
        raise Error, "#{name} is required" if clean.empty?

        clean
      end

      def document_for(workspace_public_id)
        StoreDocument.new(store: @store, namespace: NAMESPACE, key: "workspace:#{workspace_public_id}")
      end

      def read_workspace_state(workspace_public_id)
        (document_for(workspace_public_id).read || {}).fetch("entries", {})
      end

      def mutate_entry(workspace_public_id, conv_id)
        saved_entry = nil
        doc_handle = document_for(workspace_public_id)
        attempts = 0
        begin
          attempts += 1
          doc_handle.change do |doc|
            entries = (doc["entries"] || {}).transform_values(&:dup)
            row = (entries[conv_id] || {}).dup
            yield row
            if row.empty?
              entries.delete(conv_id)
            else
              entries[conv_id] = row
            end
            saved_entry = row
            doc.replace("entries" => entries)
          end
        rescue CybrosAgent::Api::Conflict
          retry if attempts < 8
          raise
        end
        saved_entry
      end
  end
end
