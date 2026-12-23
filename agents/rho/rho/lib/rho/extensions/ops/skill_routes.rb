require_relative "../../skill_drafts"

module Rho
  module Extensions
    module Ops
      # The CLI and WebUI edit the Agent and Workspace default collections.
      # Model-authored proposals land in SkillDrafts and activate only when a
      # human approves them here.
      module SkillRoutes
        PREFIX = "skills/".freeze
        SCOPES = %w[agent workspace].freeze

        class ProposeTool
          NAME = "propose_skill".freeze
          ENVIRONMENT_REQUIRED = false
          DESCRIPTION = <<~TEXT.strip.freeze
            Propose a reusable Personal (`agent`) or shared (`workspace`) skill draft from a proven workflow or explicit user request. Saving a draft never activates instructions immediately; the owner reviews and approves it in Skills before Nexus publishes `skills/<name>`.
          TEXT
          SCHEMA = {
            "type" => "object",
            "properties" => {
              "name" => { "type" => "string", "description" => "Lowercase hyphenated skill identifier, e.g. weekly-digest or pr-triage." },
              "scope" => { "type" => "string", "enum" => SCOPES, "description" => "Target scope: agent (personal across workspaces) or workspace (shared here)." },
              "description" => { "type" => "string", "description" => "Concise summary shown in the skill catalog when deciding whether to load this skill." },
              "content" => { "type" => "string", "description" => "Complete Markdown instructions for carrying out the skill." },
            },
            "required" => %w[name scope description content],
            "additionalProperties" => false,
          }.freeze
          EFFECT_PROFILE = {
            "kind" => "write", "destructive" => false, "effect_scope" => "closed",
            "idempotency" => "intrinsic", "reconciliation" => "none",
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
            payload = {
              "name" => args.fetch("name"),
              "scope" => args.fetch("scope"),
              "description" => args.fetch("description"),
              "content" => args.fetch("content"),
              "conversation_public_id" => execution&.conversation_public_id,
              "workspace_public_id" => execution&.workspace_public_id,
            }.compact
            response = @core.post(@core.require_daemon, "/skills/drafts", payload, budget: Rho::Core::Budget::KERNEL_ROUND_TRIP)
            document = @core.parse(response)
            unless response.code.to_i == 201
              message = document.dig("error", "message") || "the daemon refused to save the skill draft"
              return Rho::Env::Result.error(message)
            end
            Rho::Env::Result.ok(JSON.generate(document.fetch("skill_draft")))
          rescue KeyError, Rho::Error => error
            Rho::Env::Result.error(error.message)
          end
        end

        class << self
          def register(api)
            api.register_route("GET", "/skills") { |request, ctx| list(request, ctx) }
            api.register_route("POST", "/skills/push") { |request, ctx| push(request, ctx) }
            api.register_route("GET", "/skills/show") { |request, ctx| show(request, ctx) }
            api.register_route("POST", "/skills/rm") { |request, ctx| remove(request, ctx) }
            api.register_route("GET", "/skills/drafts") { |request, ctx| list_drafts(request, ctx) }
            api.register_route("POST", "/skills/drafts") { |request, ctx| create_draft(request, ctx) }
            api.register_route("POST", "/skills/drafts/approve") { |request, ctx| approve_draft(request, ctx) }
            api.register_route("POST", "/skills/drafts/dismiss") { |request, ctx| dismiss_draft(request, ctx) }
            api.register_tool(ProposeTool.for_home(api.host.home), serves: :agent) if api.serves?(:agent)
          end

          def list(_request, ctx)
            ctx.member_plane do |client, workspace_public_id|
              collections = SCOPES.to_h { |scope| [scope, default_collection(client, workspace_public_id, scope)] }
              documents = collections.transform_values do |collection|
                collection ? client.memory_collections.documents(collection.public_id).list.select { |row| row.path.start_with?(PREFIX) } : []
              end
              [200, { skills: { agent: documents.fetch("agent").map { |row| skill_row(row) },
                workspace: documents.fetch("workspace").map { |row| skill_row(row) },
                collections: collections.transform_values { |row| row&.to_h }, project: project_documents(ctx) } }]
            end
          end

          # THE SPLIT ALREADY DONE by the CLI (`Rho::Env::Skills`, the
          # runner's own parser — the file is where the person's terminal
          # is): the body carries the row's three fields and the rung.
          def push(request, ctx)
            ctx.member_plane(request, body: true) do |client, workspace_public_id, _about, body|
              scope = body["scope"].to_s
              next Rho::Daemon::Refusal.malformed("scope must be agent or workspace") unless SCOPES.include?(scope)

              name = body["name"].to_s
              next Rho::Daemon::Refusal.malformed("name is required") if name.empty?
              content = String.try_convert(body["content"])
              next Rho::Daemon::Refusal.malformed("content must be a string") if content.nil?

              written = memory_door(client, workspace_public_id, scope, expected: body.fetch("expected_collection_public_id").to_s).write("skills/#{name}", content,
                description: body["description"], expected_public_id: body.fetch("expected_public_id"),
                expected_lock_version: body.fetch("expected_lock_version"))
              [201, { memory: written.to_h }]
            end
          rescue KeyError => error
            Rho::Daemon::Refusal.parameter_missing(error.key)
          end

          def show(request, ctx)
            query = ControlServer.query(request)
            scope, name = query.values_at("scope", "name").map(&:to_s)
            return Rho::Daemon::Refusal.malformed("scope must be agent or workspace") unless SCOPES.include?(scope)
            return Rho::Daemon::Refusal.malformed("name is required") if name.empty?

            ctx.member_plane do |client, workspace_public_id|
              [200, { memory: memory_door(client, workspace_public_id, scope).read("skills/#{name}").to_h }]
            end
          end

          def remove(request, ctx)
            ctx.member_plane(request, body: true) do |client, workspace_public_id, _about, body|
              scope, name = body.values_at("scope", "name").map(&:to_s)
              next Rho::Daemon::Refusal.malformed("scope must be agent or workspace") unless SCOPES.include?(scope)
              next Rho::Daemon::Refusal.malformed("name is required") if name.empty?

              path = "skills/#{name}"
              memory_door(client, workspace_public_id, scope, expected: body.fetch("expected_collection_public_id").to_s).delete(path,
                expected_public_id: body.fetch("expected_public_id"), expected_lock_version: body.fetch("expected_lock_version"))
              [200, { deleted: { path: path } }]
            end
          rescue KeyError => error
            Rho::Daemon::Refusal.parameter_missing(error.key)
          end

          def list_drafts(request, ctx)
            ctx.member_plane(request, require_workspace: false) do |client, *|
              drafts = Rho::SkillDrafts.new(store: -> { client.profile.store_entries }, clock: ctx.clock).list
              [200, { skill_drafts: drafts.map(&:to_h) }]
            end
          end

          def create_draft(request, ctx)
            ctx.member_plane(request, body: true, require_workspace: false) do |client, workspace_public_id, _about, body|
              store = Rho::SkillDrafts.new(store: -> { client.profile.store_entries }, clock: ctx.clock)
              draft = store.propose(
                name: body.fetch("name", ""),
                scope: body.fetch("scope", ""),
                description: body.fetch("description", ""),
                content: body.fetch("content", ""),
                conversation_public_id: body["conversation_public_id"],
                workspace_public_id: body["workspace_public_id"] || workspace_public_id,
              )
              [201, { skill_draft: draft.to_h }]
            end
          rescue Rho::SkillDrafts::Error => error
            Rho::Daemon::Refusal.new(status: 422, code: "skill_draft_invalid", message: error.message)
          end

          def approve_draft(request, ctx)
            ctx.member_plane(request, body: true, require_workspace: false) do |client, _workspace, _about, body|
              public_id = body["public_id"].to_s
              next Rho::Daemon::Refusal.malformed("public_id is required") if public_id.empty?

              drafts = Rho::SkillDrafts.new(store: -> { client.profile.store_entries }, clock: ctx.clock)
              draft = drafts.fetch(public_id)
              unless body["revision"] == draft.revision
                next Rho::Daemon::Refusal.new(status: 409, code: "skill_draft_changed",
                  message: "Refresh and review the current skill draft before approving it")
              end
              target_workspace = draft.workspace_public_id
              if draft.scope == "workspace" && body["workspace_public_id"] && body["workspace_public_id"] != target_workspace
                next Rho::Daemon::Refusal.malformed("workspace_public_id must match the proposed workspace")
              end
              if draft.scope == "workspace" && target_workspace.to_s.empty?
                next Rho::Daemon::Refusal.malformed("workspace_public_id is required to approve a workspace skill")
              end

              collection = default_collection(client, target_workspace, draft.scope)
              unless collection
                next Rho::Daemon::Refusal.new(status: 422, code: "memory_scope_unavailable",
                  message: "The target #{draft.scope} memory collection is unavailable")
              end
              door = client.memory_collections.documents(collection.public_id)
              path = "skills/#{draft.name}"
              existing = door.list.find { |row| row.path == path }
              written = door.write(
                path,
                draft.content,
                description: draft.description,
                expected_public_id: existing&.public_id,
                expected_lock_version: existing&.lock_version,
              )
              drafts.remove(draft.public_id, revision: draft.revision)
              [201, { memory: written.to_h, approved_draft_public_id: draft.public_id }]
            end
          rescue Rho::SkillDrafts::Error => error
            Rho::Daemon::Refusal.new(status: 404, code: "not_found", message: error.message)
          end

          def dismiss_draft(request, ctx)
            ctx.member_plane(request, body: true, require_workspace: false) do |client, _workspace, _about, body|
              public_id = body["public_id"].to_s
              next Rho::Daemon::Refusal.malformed("public_id is required") if public_id.empty?

              removed = Rho::SkillDrafts.new(store: -> { client.profile.store_entries }, clock: ctx.clock).remove(public_id)
              [200, { dismissed: { public_id: removed.public_id, name: removed.name, scope: removed.scope } }]
            end
          rescue Rho::SkillDrafts::Error => error
            Rho::Daemon::Refusal.new(status: 404, code: "not_found", message: error.message)
          end

          private

            def default_collection(client, workspace_public_id, scope)
              owner = scope == "agent" ? client.profile : client.workspace(workspace_public_id)
              owner.memory_collections.list(default: true).items.first
            end

            def memory_door(client, workspace_public_id, scope, expected: nil)
              collection = default_collection(client, workspace_public_id, scope)
              raise CybrosAgent::Api::InvalidRequest.new("The default collection is unavailable", code: "memory_scope_unavailable") unless collection
              if expected && collection.public_id != expected
                raise CybrosAgent::Api::Conflict.new("The selected collection changed", code: "stale_object")
              end

              client.memory_collections.documents(collection.public_id)
            end

            # What the runner address announces for the root of the moment:
            # the registry's runner projection over the root's environment —
            # `RunDeclaration.documents`, the announcement's own reader — or
            # nil while no root is set (nothing is announced from nowhere).
            def project_documents(ctx)
              root = ctx.environment.root
              return nil if root.nil?

              RunDeclaration.documents(registry: ctx.registry.serving(:runner),
                environment: Rho::Env::Environment.local(root: root))
            end

            def skill_row(row)
              { name: row.path.delete_prefix(PREFIX), collection_public_id: row.collection_public_id, path: row.path, public_id: row.public_id,
                lock_version: row.lock_version, description: row.description,
                bytesize: row.bytesize, written_at: row.written_at }
            end
        end
      end
    end
  end
end
