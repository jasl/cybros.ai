require_relative "channels"

module Rho
  # Unified Routines view and authoring over two orthogonal triggers:
  # 1. Time Routines -> Nexus `Schedule` (`once | interval | daily`, `wake: auto | passive`)
  # 2. Event Routines -> `Rho::Channels` Event Rules (`source_key`, `pattern`, `does: act | check_in`)
  # Every routine presents a four-part sentence shape: What, Starts, Does, Until.
  class Routines
    CHECK_IN_PREFIX = "[Check-in Routine: stay silent and report concisely only if something material changed or needs human action]\n".freeze

    def initialize(channels:)
      @channels = channels
    end

    def list(client:, workspace_public_id:)
      schedules = client.workspace(workspace_public_id).schedules.list(limit: 100).items
      time_rows = schedules.map { |row| project_schedule(row) }
      sources_by_key = @channels.sources.to_h { |src| [src.fetch("source_key"), src] }
      event_rows = @channels.event_rules.map { |rule| project_event_rule(rule, sources_by_key) }
      {
        "routines" => time_rows + event_rows,
        "time_routines" => time_rows,
        "event_routines" => event_rows,
        "attention_policy" => @channels.attention_policy,
        "observations" => @channels.overview.fetch("observations"),
      }
    end

    def self.does_for_wake(wake)
      wake.to_s == "passive" ? "check_in" : "act"
    end

    def self.wake_for_does(does)
      does.to_s == "check_in" ? "passive" : "auto"
    end

    def self.prepare_prompt(prompt, does:)
      clean = prompt.to_s.strip
      if does.to_s == "check_in" && !clean.start_with?(CHECK_IN_PREFIX.strip)
        "#{CHECK_IN_PREFIX}#{clean}"
      else
        clean
      end
    end

    private

      def project_schedule(schedule)
        raw = schedule.to_h
        wake = raw.fetch(:wake, "auto").to_s
        prompt = raw.fetch(:prompt, "").to_s.delete_prefix(CHECK_IN_PREFIX)
        {
          "kind" => "time",
          "public_id" => raw.fetch(:public_id),
          "conversation_public_id" => raw[:conversation_public_id],
          "name" => raw[:name] || prompt.lines.first.to_s.strip.slice(0, 60),
          "what" => prompt,
          "starts" => raw[:rule],
          "does" => self.class.does_for_wake(wake),
          "wake" => wake,
          "status" => raw.fetch(:status),
          "enabled" => raw.fetch(:status) == "active",
          "lock_version" => raw[:lock_version],
          "next_run_at" => raw[:next_run_at],
          "last_run_at" => raw[:last_run_at],
        }.compact
      end

      def project_event_rule(rule, sources_by_key)
        src_key = rule.fetch("source_key")
        accept_mode = src_key == "*" ? "observe" : (sources_by_key.dig(src_key, "accept_mode") || "observe")
        {
          "kind" => "event",
          "public_id" => rule.fetch("public_id"),
          "name" => rule.fetch("name"),
          "what" => rule.fetch("instructions"),
          "starts" => {
            "type" => "event",
            "source_key" => src_key,
            "pattern" => rule["pattern"],
          }.compact,
          "does" => rule.fetch("does"),
          "accept_mode" => accept_mode,
          "status" => rule.fetch("enabled") ? (accept_mode == "auto" ? "active" : "observe") : "paused",
          "enabled" => rule.fetch("enabled"),
          "updated_at" => rule["updated_at"],
        }.compact
      end
  end
end
