require_relative "../../channels"
require_relative "../../routines"
require_relative "../../inbox"

module Rho
  module Extensions
    module Ops
      # Operator and model coordination surfaces for Personal Superagent
      # workflows: Personal Desk, Whose-Turn Inbox, unified Routines, semantic
      # Channel Sources/Gate/Webhook intake, ThreadSubscriptions, Handback, and
      # Outbox lease-claim dispatch.
      module SuperagentRoutes
        class ChannelDispatchTool
          NAME = "channel_dispatch".freeze
          ENVIRONMENT_REQUIRED = false
          DESCRIPTION = <<~TEXT.strip.freeze
            Coordinate external threads and channel delivery for this conversation:
            - `reply`: enqueue a semantic message (`acknowledgement`, `answer`, `attention`, or `result`) onto the durable Outbox for `(channel_key, thread_key)`. Keep intermediate progress silent.
            - `subscribe`: attach `(source_key, thread_key)` to this conversation in `active` (owns human follow-ups) or `context_only` (silent context) mode.
            - `unsubscribe`: drop an unrelated thread subscription from this conversation.
            - `handback`: return an out-of-scope human follow-up (`trigger_public_id` + one-sentence `reason`) to the Personal Desk router.
          TEXT
          SCHEMA = {
            "type" => "object",
            "properties" => {
              "action" => { "type" => "string", "enum" => %w[reply subscribe unsubscribe handback] },
              "channel_key" => { "type" => "string", "description" => "Target channel key for `reply`, e.g. telegram:<connection_id> or webhook:<name>." },
              "source_key" => { "type" => "string", "description" => "Event source key for `subscribe` or `unsubscribe`." },
              "thread_key" => { "type" => "string", "description" => "Thread identifier on the source or channel." },
              "purpose" => { "type" => "string", "enum" => Rho::Channels::PURPOSES, "description" => "Semantic purpose for `reply`." },
              "body" => { "type" => "string", "description" => "Concise message text for `reply`." },
              "proactive" => { "type" => "boolean", "description" => "Set true when `reply` is unsolicited background/routine output so quiet-hours and daily limits apply." },
              "mode" => { "type" => "string", "enum" => Rho::Channels::SUBSCRIPTION_MODES, "description" => "Subscription mode (`active` default or `context_only`)." },
              "trigger_public_id" => { "type" => "string", "description" => "Trigger UUID to return for `handback`." },
              "reason" => { "type" => "string", "description" => "One-sentence explanation for `handback`." },
            },
            "required" => ["action"],
            "additionalProperties" => false,
          }.freeze
          EFFECT_PROFILE = {
            "kind" => "write", "destructive" => false, "effect_scope" => "open",
            "idempotency" => "none", "reconciliation" => "none",
          }.freeze

          def self.for_home(home)
            tool = Class.new(self)
            constants(false).each { |name| tool.const_set(name, const_get(name)) }
            tool.define_method(:initialize) { |env:| super(env: env, core: Rho::Core.new(home: home)) }
            tool
          end

          def initialize(env:, core:)
            @env = env
            @core = core
          end

          def call(args)
            @env.raise_if_cancelled!
            execution = Rho::Env::ExecutionContext.current
            conv_id = execution&.conversation_public_id
            ws_id = execution&.workspace_public_id
            action = args.fetch("action").to_s
            path, payload = case action
            when "reply"
              ["/channels/outbox/enqueue", {
                "workspace_public_id" => ws_id,
                "conversation_public_id" => conv_id,
                "channel_key" => args.fetch("channel_key", ""),
                "thread_key" => args.fetch("thread_key", ""),
                "purpose" => args.fetch("purpose", "result"),
                "body" => args.fetch("body", ""),
                "proactive" => args["proactive"] == true,
              }.compact]
            when "subscribe"
              ["/conversations/subscriptions", {
                "workspace_public_id" => ws_id,
                "public_id" => conv_id,
                "source_key" => args.fetch("source_key", ""),
                "thread_key" => args.fetch("thread_key", ""),
                "mode" => args.fetch("mode", "active"),
              }.compact]
            when "unsubscribe"
              ["/conversations/subscriptions/rm", {
                "workspace_public_id" => ws_id,
                "public_id" => conv_id,
                "source_key" => args.fetch("source_key", ""),
                "thread_key" => args.fetch("thread_key", ""),
              }.compact]
            when "handback"
              ["/triggers/handback", {
                "workspace_public_id" => ws_id,
                "conversation_public_id" => conv_id,
                "trigger_public_id" => args.fetch("trigger_public_id", ""),
                "reason" => args.fetch("reason", ""),
              }.compact]
            else
              return Rho::Env::Result.error("unknown channel_dispatch action: #{action}")
            end

            response = @core.post(@core.require_daemon, path, payload, budget: Rho::Core::Budget::KERNEL_ROUND_TRIP)
            document = @core.parse(response)
            unless (200..201).cover?(response.code.to_i)
              return Rho::Env::Result.error(document.dig("error", "message") || "channel_dispatch #{action} refused")
            end
            Rho::Env::Result.ok(JSON.generate(document))
          rescue KeyError, Rho::Error => error
            Rho::Env::Result.error(error.message)
          end
        end

        class << self
          def register(api)
            api.register_route("POST", "/personal_desk") { |request, ctx| personal_desk(request, ctx) }
            api.register_route("GET", "/inbox") { |request, ctx| inbox(request, ctx) }
            api.register_route("POST", "/inbox/snooze") { |request, ctx| inbox_snooze(request, ctx) }
            api.register_route("POST", "/inbox/done") { |request, ctx| inbox_done(request, ctx) }
            api.register_route("POST", "/inbox/read") { |request, ctx| inbox_read(request, ctx) }

            api.register_route("GET", "/channels") { |request, ctx| channels_overview(request, ctx) }
            api.register_route("PUT", "/channels/sources") { |request, ctx| upsert_source(request, ctx) }
            api.register_route("POST", "/channels/sources/rm") { |request, ctx| remove_source(request, ctx) }
            api.register_route("PUT", "/channels/attention") { |request, ctx| update_attention(request, ctx) }
            api.register_route("POST", "/channels/webhooks/ingest") { |request, ctx| ingest_webhook(request, ctx) }
            api.register_route("POST", "/channels/outbox/enqueue") { |request, ctx| enqueue_outbox(request, ctx) }
            api.register_route("POST", "/channels/outbox/drain") { |request, ctx| drain_outbox(request, ctx) }

            api.register_route("GET", "/conversations/subscriptions") { |request, ctx| list_subscriptions(request, ctx) }
            api.register_route("POST", "/conversations/subscriptions") { |request, ctx| create_subscription(request, ctx) }
            api.register_route("POST", "/conversations/subscriptions/rm") { |request, ctx| remove_subscription(request, ctx) }
            api.register_route("POST", "/triggers/handback") { |request, ctx| handback_trigger(request, ctx) }

            api.register_route("GET", "/routines") { |request, ctx| list_routines(request, ctx) }
            api.register_route("POST", "/routines/create") { |request, ctx| create_routine(request, ctx) }
            api.register_route("POST", "/routines/update") { |request, ctx| update_routine(request, ctx) }
            api.register_route("POST", "/routines/toggle") { |request, ctx| toggle_routine(request, ctx) }
            api.register_route("POST", "/routines/rm") { |request, ctx| remove_routine(request, ctx) }

            api.register_tool(ChannelDispatchTool.for_home(api.host.home), serves: :agent) if api.serves?(:agent)
          end

          def personal_desk(request, ctx)
            ctx.member_plane(request, body: true) do |client, workspace_public_id, _about, body|
              runner = body["attach_runner"] == true ? ctx.runner_selection(body) : nil
              speaker_id = Speakers.owner(client: client, agent_public_id: ctx.own_user_public_id).public_id
              desk = ctx.personal_desk(
                client: client,
                workspace_public_id: workspace_public_id,
                default_runner_executor_public_id: runner,
                owner_speaker_public_id: speaker_id,
              )
              [200, { conversation: Conversations.document(desk, ctx) }]
            end
          end

          def inbox(request, ctx)
            ctx.member_plane(request) do |client, workspace_public_id|
              channels = channels_store(client, ctx)
              desk_id = channels.overview.dig("desks", workspace_public_id)
              active_runs = followed_runs_by_conversation(ctx)
              service = Rho::Inbox.new(store: -> { client.profile.store_entries }, clock: ctx.clock)
              [200, { inbox: service.partition(client: client, workspace_public_id: workspace_public_id, active_runs: active_runs, desk_public_id: desk_id) }]
            end
          end

          def inbox_snooze(request, ctx)
            ctx.member_plane(request, body: true) do |client, workspace_public_id, _about, body|
              service = Rho::Inbox.new(store: -> { client.profile.store_entries }, clock: ctx.clock)
              entry = service.snooze(
                workspace_public_id: workspace_public_id,
                conversation_public_id: body.fetch("public_id", ""),
                until_at: body["until_at"],
              )
              [200, { inbox_entry: entry }]
            end
          rescue Rho::Inbox::Error => error
            Rho::Daemon::Refusal.malformed(error.message)
          end

          def inbox_done(request, ctx)
            ctx.member_plane(request, body: true) do |client, workspace_public_id, _about, body|
              service = Rho::Inbox.new(store: -> { client.profile.store_entries }, clock: ctx.clock)
              result = service.complete(
                client: client,
                workspace_public_id: workspace_public_id,
                conversation_public_id: body.fetch("public_id", ""),
              )
              [200, result]
            end
          rescue Rho::Inbox::Error => error
            Rho::Daemon::Refusal.malformed(error.message)
          end

          def inbox_read(request, ctx)
            ctx.member_plane(request, body: true) do |client, workspace_public_id, _about, body|
              service = Rho::Inbox.new(store: -> { client.profile.store_entries }, clock: ctx.clock)
              entry = service.mark_read(
                workspace_public_id: workspace_public_id,
                conversation_public_id: body.fetch("public_id", ""),
                activity_at: body["activity_at"],
              )
              [200, { inbox_entry: entry }]
            end
          rescue Rho::Inbox::Error => error
            Rho::Daemon::Refusal.malformed(error.message)
          end

          def channels_overview(request, ctx)
            ctx.member_plane(request) do |client, workspace_public_id|
              overview = channels_store(client, ctx).overview
              outbox = client.workspace(workspace_public_id).outbox_messages.list(limit: 30).map(&:to_h)
              [200, { channels: overview.merge("outbox_messages" => outbox) }]
            end
          end

          def upsert_source(request, ctx)
            ctx.member_plane(request, body: true, require_workspace: false) do |client, _ws, _about, body|
              source = channels_store(client, ctx).upsert_source(
                source_key: body.fetch("source_key", ""),
                name: body.fetch("name", ""),
                kind: body.fetch("kind", "webhook"),
                enabled: body.fetch("enabled", true),
                target: body.fetch("target", BotSettings::PERSONAL_ID),
                accept_mode: body.fetch("accept_mode", "observe"),
                allowed_senders: body["allowed_senders"],
                allowed_bots: body["allowed_bots"],
              )
              [200, { source: source }]
            end
          rescue Rho::Channels::Error => error
            Rho::Daemon::Refusal.new(status: 422, code: "channel_source_invalid", message: error.message)
          end

          def remove_source(request, ctx)
            ctx.member_plane(request, body: true, require_workspace: false) do |client, _ws, _about, body|
              removed = channels_store(client, ctx).remove_source(body.fetch("source_key", ""))
              [200, { removed: removed }]
            end
          rescue Rho::Channels::Error => error
            Rho::Daemon::Refusal.new(status: 404, code: "not_found", message: error.message)
          end

          def update_attention(request, ctx)
            ctx.member_plane(request, body: true, require_workspace: false) do |client, _ws, _about, body|
              policy = channels_store(client, ctx).update_attention_policy(
                quiet_hours: body["quiet_hours"],
                daily_proactive_limit: body["daily_proactive_limit"],
              )
              [200, { attention_policy: policy }]
            end
          rescue Rho::Channels::Error => error
            Rho::Daemon::Refusal.new(status: 422, code: "attention_policy_invalid", message: error.message)
          end

          def ingest_webhook(request, ctx)
            ctx.member_plane(request, body: true) do |client, workspace_public_id, _about, body|
              result = channels_store(client, ctx).ingest(
                client: client,
                workspace_public_id: workspace_public_id,
                source_key: body.fetch("source_key", ""),
                external_id: body.fetch("external_id", ""),
                thread_key: body.fetch("thread_key", ""),
                text: body.fetch("text", ""),
                actor_id: body["actor_id"],
                actor_kind: body.fetch("actor_kind", "human"),
                addressed: body["addressed"] == true,
                delivery_mode: body["delivery_mode"],
                payload: body.fetch("payload", {}).to_h,
                model: body["model"] || ctx.config.default_model,
              ) do |target|
                if target == BotSettings::PERSONAL_ID
                  speaker = Speakers.owner(client: client, agent_public_id: ctx.own_user_public_id)
                  ctx.personal_desk(client: client, workspace_public_id: workspace_public_id, owner_speaker_public_id: speaker.public_id)
                else
                  ctx.channel_bot_conversation(client, target, workspace_public_id)
                end
              end
              status = result["outcome"] == "stored" ? 201 : 200
              [status, result]
            end
          rescue Rho::Channels::Error => error
            Rho::Daemon::Refusal.malformed(error.message)
          end

          def enqueue_outbox(request, ctx)
            ctx.member_plane(request, body: true) do |client, workspace_public_id, _about, body|
              result = channels_store(client, ctx).enqueue_reply(
                client: client,
                workspace_public_id: workspace_public_id,
                channel_key: body.fetch("channel_key", ""),
                thread_key: body.fetch("thread_key", ""),
                body: body.fetch("body", ""),
                purpose: body.fetch("purpose", "result"),
                conversation_public_id: body["conversation_public_id"],
                proactive: body["proactive"] == true,
                metadata: body.fetch("metadata", {}).to_h,
                idempotency_key: body["idempotency_key"] || SecureRandom.uuid,
              )
              [result["queued"] ? 201 : 200, result]
            end
          rescue Rho::Channels::Error => error
            Rho::Daemon::Refusal.malformed(error.message)
          end

          def drain_outbox(request, ctx)
            ctx.member_plane(request, body: true) do |client, workspace_public_id, _about, body|
              results = channels_store(client, ctx).drain_outbox(
                client: client,
                workspace_public_id: workspace_public_id,
                channel_key: body["channel_key"],
                limit: Integer(body.fetch("limit", 20), exception: false) || 20,
                lease_seconds: Integer(body.fetch("lease_seconds", 30), exception: false) || 30,
              )
              [200, { settlements: results }]
            end
          end

          def list_subscriptions(request, ctx)
            query = ControlServer.query(request)
            public_id = query.fetch("public_id", "").to_s
            return Rho::Daemon::Refusal.malformed("public_id is required") if public_id.empty?

            ctx.member_plane(request) do |client, workspace_public_id|
              subs = client.workspace(workspace_public_id).conversation(public_id).thread_subscriptions.list
              [200, { thread_subscriptions: subs.map(&:to_h) }]
            end
          end

          def create_subscription(request, ctx)
            ctx.member_plane(request, body: true) do |client, workspace_public_id, _about, body|
              public_id = body.fetch("public_id", "").to_s
              next Rho::Daemon::Refusal.malformed("public_id is required") if public_id.empty?

              sub = client.workspace(workspace_public_id).conversation(public_id).thread_subscriptions.create(
                source_key: body.fetch("source_key", ""),
                thread_key: body.fetch("thread_key", ""),
                mode: body.fetch("mode", "active"),
              )
              [201, { thread_subscription: sub.to_h }]
            end
          end

          def remove_subscription(request, ctx)
            ctx.member_plane(request, body: true) do |client, workspace_public_id, _about, body|
              public_id = body.fetch("public_id", "").to_s
              next Rho::Daemon::Refusal.malformed("public_id is required") if public_id.empty?

              door = client.workspace(workspace_public_id).conversation(public_id).thread_subscriptions
              sub_id = body["subscription_public_id"].to_s
              if sub_id.empty?
                found = door.list.find do |row|
                  row.source_key == body["source_key"].to_s && row.thread_key == body["thread_key"].to_s
                end
                next Rho::Daemon::Refusal.new(status: 404, code: "not_found", message: "No matching thread subscription") unless found

                sub_id = found.public_id
              end
              door.delete(sub_id)
              [200, { deleted: { public_id: sub_id } }]
            end
          end

          def handback_trigger(request, ctx)
            ctx.member_plane(request, body: true) do |client, workspace_public_id, _about, body|
              conv_id = body.fetch("conversation_public_id", "").to_s
              channels = channels_store(client, ctx)
              trigger_id = channels.resolve_trigger_public_id(
                workspace_public_id: workspace_public_id,
                trigger_public_id: body["trigger_public_id"],
                source_key: body["source_key"],
                thread_key: body["thread_key"],
                external_id: body["external_id"],
              ).to_s
              reason = body.fetch("reason", "").to_s.strip
              if conv_id.empty? || reason.empty?
                next Rho::Daemon::Refusal.malformed("conversation_public_id and reason are required")
              end
              if trigger_id.empty?
                next Rho::Daemon::Refusal.new(status: 404, code: "not_found", message: "No matching trigger. Supply its public ID.")
              end

              speaker_id = Speakers.owner(client: client, agent_public_id: ctx.own_user_public_id).public_id
              desk = ctx.personal_desk(
                client: client,
                workspace_public_id: workspace_public_id,
                owner_speaker_public_id: speaker_id,
              )
              outcome = client.workspace(workspace_public_id).triggers.handback(
                trigger_id,
                conversation_public_id: conv_id,
                reason: reason,
                router_conversation_public_id: desk.public_id,
                model: ctx.config.default_model,
              )
              [200, { handback: outcome.to_h }]
            end
          end

          def list_routines(request, ctx)
            ctx.member_plane(request) do |client, workspace_public_id|
              routines = Rho::Routines.new(channels: channels_store(client, ctx))
              [200, routines.list(client: client, workspace_public_id: workspace_public_id)]
            end
          end

          def create_routine(request, ctx)
            ctx.member_plane(request, body: true) do |client, workspace_public_id, _about, body|
              kind = body.fetch("kind", "time").to_s
              channels = channels_store(client, ctx)
              if kind == "event"
                created = channels.create_event_routine(
                  name: body.fetch("name", ""),
                  source_key: body.fetch("source_key", "*"),
                  pattern: body["pattern"],
                  instructions: body.fetch("what", body.fetch("instructions", "")),
                  does: body.fetch("does", "act"),
                  enabled: body.fetch("enabled", true),
                )
                [201, { routine: created.merge("kind" => "event") }]
              else
                conv_id = body["conversation_public_id"].to_s
                if conv_id.empty?
                  speaker_id = Speakers.owner(client: client, agent_public_id: ctx.own_user_public_id).public_id
                  conv_id = ctx.personal_desk(
                    client: client,
                    workspace_public_id: workspace_public_id,
                    owner_speaker_public_id: speaker_id,
                  ).public_id
                end
                does = body.fetch("does", "act").to_s
                wake = Rho::Routines.wake_for_does(does)
                prompt = Rho::Routines.prepare_prompt(body.fetch("what", body.fetch("prompt", "")), does: does)
                schedule_body = {
                  "public_id" => conv_id,
                  "name" => body["name"],
                  "prompt" => prompt,
                  "rule" => body.fetch("rule"),
                  "wake" => wake,
                  "model" => body["model"],
                  "idempotency_key" => body["idempotency_key"] || SecureRandom.uuid,
                }.compact
                workspace = client.workspace(workspace_public_id)
                execution = ctx.conversation_execution(client, workspace, conv_id, body: schedule_body)
                next execution if execution in Rho::Daemon::Refusal

                names = ctx.conversation_tool_names(conv_id, workspace, client: client, include_contexts: true)
                next names if names in Rho::Daemon::Refusal

                fields = {
                  prompt: prompt,
                  rule: schedule_body.fetch("rule"),
                  wake: wake,
                  name: body["name"],
                  speaker_public_id: Speakers.owner(client: client, agent_public_id: ctx.own_user_public_id).public_id,
                }.merge(execution.slice(:model, :model_selection, :fallback_models)).merge(names.compact).compact
                created_sched = workspace.conversation(conv_id).schedules.create(**fields, idempotency_key: schedule_body.fetch("idempotency_key"))
                [201, { routine: created_sched.schedule.to_h.merge(kind: "time", does: does) }]
              end
            end
          rescue KeyError => error
            Rho::Daemon::Refusal.parameter_missing(error.key)
          rescue Rho::Channels::Error => error
            Rho::Daemon::Refusal.new(status: 422, code: "routine_invalid", message: error.message)
          end

          def update_routine(request, ctx)
            ctx.member_plane(request, body: true) do |client, workspace_public_id, _about, body|
              kind = body.fetch("kind", "time").to_s
              if kind == "event"
                updated = channels_store(client, ctx).update_event_routine(
                  body.fetch("public_id", ""),
                  name: body["name"],
                  source_key: body["source_key"],
                  pattern: body.key?("pattern") ? body["pattern"] : :keep,
                  instructions: body["what"] || body["instructions"],
                  does: body["does"],
                  enabled: body["enabled"],
                )
                [200, { routine: updated.merge("kind" => "event") }]
              else
                conv_id = body.fetch("conversation_public_id", "").to_s
                next Rho::Daemon::Refusal.malformed("conversation_public_id is required") if conv_id.empty?

                does = body["does"]
                fields = {}
                fields[:name] = body["name"] if body.key?("name")
                if body.key?("what") || body.key?("prompt")
                  fields[:prompt] = Rho::Routines.prepare_prompt(body["what"] || body["prompt"], does: does || "act")
                end
                fields[:rule] = body["rule"] if body.key?("rule")
                fields[:wake] = Rho::Routines.wake_for_does(does) if does
                updated = client.workspace(workspace_public_id).conversation(conv_id).schedules.update(
                  body.fetch("public_id"),
                  expected_lock_version: body.fetch("expected_lock_version"),
                  **fields,
                )
                [200, { routine: updated.to_h.merge(kind: "time") }]
              end
            end
          rescue KeyError => error
            Rho::Daemon::Refusal.parameter_missing(error.key)
          rescue Rho::Channels::Error => error
            Rho::Daemon::Refusal.new(status: 422, code: "routine_invalid", message: error.message)
          end

          def toggle_routine(request, ctx)
            ctx.member_plane(request, body: true) do |client, workspace_public_id, _about, body|
              kind = body.fetch("kind", "time").to_s
              enabled = body.fetch("enabled") == true
              if kind == "event"
                updated = channels_store(client, ctx).update_event_routine(body.fetch("public_id", ""), enabled: enabled)
                [200, { routine: updated.merge("kind" => "event") }]
              else
                conv_id = body.fetch("conversation_public_id", "").to_s
                next Rho::Daemon::Refusal.malformed("conversation_public_id is required") if conv_id.empty?

                verb = enabled ? :resume : :pause
                row = client.workspace(workspace_public_id).conversation(conv_id).schedules.public_send(verb, body.fetch("public_id"))
                [200, { routine: row.to_h.merge(kind: "time") }]
              end
            end
          rescue KeyError => error
            Rho::Daemon::Refusal.parameter_missing(error.key)
          rescue Rho::Channels::Error => error
            Rho::Daemon::Refusal.new(status: 404, code: "not_found", message: error.message)
          end

          def remove_routine(request, ctx)
            ctx.member_plane(request, body: true) do |client, workspace_public_id, _about, body|
              kind = body.fetch("kind", "time").to_s
              if kind == "event"
                removed = channels_store(client, ctx).remove_event_routine(body.fetch("public_id", ""))
                [200, { removed: removed }]
              else
                conv_id = body.fetch("conversation_public_id", "").to_s
                next Rho::Daemon::Refusal.malformed("conversation_public_id is required") if conv_id.empty?

                row = client.workspace(workspace_public_id).conversation(conv_id).schedules.cancel(body.fetch("public_id"))
                [200, { routine: row.to_h.merge(kind: "time") }]
              end
            end
          rescue KeyError => error
            Rho::Daemon::Refusal.parameter_missing(error.key)
          rescue Rho::Channels::Error => error
            Rho::Daemon::Refusal.new(status: 404, code: "not_found", message: error.message)
          end

          private

            def channels_store(client, ctx)
              Rho::Channels.new(store: -> { client.profile.store_entries }, clock: ctx.clock)
            end

            def followed_runs_by_conversation(ctx)
              result = {}
              ctx.listed_followers.select(&:host?).each do |follower|
                snapshot = follower.snapshot
                next unless snapshot && snapshot.run_public_id

                result[follower.public_id] = {
                  "run_public_id" => snapshot.run_public_id,
                  "status" => snapshot.run_status,
                  "turn_status" => snapshot.status,
                }
              end
              result
            end
        end
      end
    end
  end
end
