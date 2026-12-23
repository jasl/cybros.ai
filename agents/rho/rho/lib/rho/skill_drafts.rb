require "digest"
require "json"
require "securerandom"
require "time"
require_relative "store_document"

module Rho
  # Pending skill proposals authored by the Personal Agent or WebUI before a
  # human reviews and publishes them into an Agent or Workspace MemoryCollection.
  # Keeping drafts in a separate profile Store preserves Nexus's rule that
  # model-callable tools never write active `skills/` instructions directly.
  class SkillDrafts
    class Error < Rho::Error; end

    NAMESPACE = "rho.skill_drafts".freeze
    KEY = "catalog".freeze
    SCOPES = %w[agent workspace].freeze
    SKILL_NAME = /\A[a-z0-9](?:[a-z0-9-]{0,62}[a-z0-9])?\z/
    MAX_DESCRIPTION_BYTES = 1024
    MAX_CONTENT_BYTES = 65_536
    MAX_DRAFTS = 32

    Entry = Data.define(
      :public_id, :name, :scope, :description, :content,
      :conversation_public_id, :workspace_public_id, :created_at, :updated_at
    ) do
      def self.from_h(row)
        new(
          public_id: row.fetch("public_id").to_s,
          name: row.fetch("name").to_s,
          scope: row.fetch("scope").to_s,
          description: row.fetch("description").to_s,
          content: row.fetch("content").to_s,
          conversation_public_id: row["conversation_public_id"]&.to_s,
          workspace_public_id: row["workspace_public_id"]&.to_s,
          created_at: row.fetch("created_at").to_s,
          updated_at: row.fetch("updated_at").to_s,
        )
      end

      def revision
        Digest::SHA256.hexdigest(JSON.generate([name, scope, description, content, conversation_public_id, workspace_public_id]))
      end

      def to_h = super.compact.merge(revision: revision)
    end

    def initialize(store:, clock: -> { Time.now })
      @document = StoreDocument.new(store: store, namespace: NAMESPACE, key: KEY)
      @clock = clock
    end

    def list
      rows = (@document.read || {}).fetch("drafts", [])
      rows.map { |row| Entry.from_h(row) }
    end

    def fetch(public_id)
      id = public_id.to_s
      row = (@document.read || {}).fetch("drafts", []).find { |entry| entry.fetch("public_id") == id }
      raise Error, "No skill draft with public id #{id}" if row.nil?

      Entry.from_h(row)
    end

    def propose(name:, scope:, description:, content:, conversation_public_id: nil, workspace_public_id: nil)
      normalized = validate(name: name, scope: scope, description: description, content: content,
        conversation_public_id: conversation_public_id, workspace_public_id: workspace_public_id)
      now = @clock.call.utc.iso8601
      saved_id = nil
      saved = change_document do |catalog|
        drafts = Array(catalog["drafts"]).map(&:dup)
        identity = normalized.fetch("scope") == "workspace" ? %w[scope name workspace_public_id] : %w[scope name]
        existing = drafts.find { |row| row.values_at(*identity) == normalized.values_at(*identity) }
        if existing
          saved_id = existing.fetch("public_id")
          existing.merge!(normalized, "updated_at" => now)
        else
          if drafts.length >= MAX_DRAFTS
            raise Error, "Too many pending skill drafts (max #{MAX_DRAFTS}); approve or dismiss existing drafts first"
          end
          saved_id = SecureRandom.uuid_v7
          drafts << normalized.merge("public_id" => saved_id, "created_at" => now, "updated_at" => now)
        end
        catalog.replace("drafts" => drafts)
      end
      Entry.from_h(saved.fetch("drafts").find { |row| row.fetch("public_id") == saved_id })
    end

    def remove(public_id, revision: nil)
      id = public_id.to_s
      removed = nil
      change_document do |catalog|
        drafts = Array(catalog["drafts"]).map(&:dup)
        row = drafts.find { |candidate| candidate.fetch("public_id") == id }
        removed = row && Entry.from_h(row)
        if revision && removed&.revision != revision
          removed = nil
          next
        end
        raise Error, "No skill draft with public id #{id}" if removed.nil?

        drafts.delete(row)
        catalog.replace("drafts" => drafts)
      end
      removed
    end

    private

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

      def validate(name:, scope:, description:, content:, conversation_public_id:, workspace_public_id:)
        clean_scope = String.try_convert(scope)&.strip.to_s
        raise Error, "scope must be agent or workspace" unless SCOPES.include?(clean_scope)

        if clean_scope == "workspace" && !presence(workspace_public_id)
          raise Error, "workspace_public_id is required for a workspace skill"
        end

        clean_name = String.try_convert(name)&.strip.to_s
        raise Error, "skill name must match lowercase [a-z0-9] with single hyphens (max 64 chars)" unless clean_name.match?(SKILL_NAME)

        clean_desc = String.try_convert(description)&.strip.to_s
        if clean_desc.empty? || !clean_desc.valid_encoding? || clean_desc.encode(Encoding::UTF_8).bytesize > MAX_DESCRIPTION_BYTES
          raise Error, "description is required and must fit within #{MAX_DESCRIPTION_BYTES} UTF-8 bytes"
        end

        clean_content = String.try_convert(content)
        if clean_content.nil? || clean_content.strip.empty? || !clean_content.valid_encoding? ||
            clean_content.encode(Encoding::UTF_8).bytesize > MAX_CONTENT_BYTES
          raise Error, "content is required and must fit within #{MAX_CONTENT_BYTES} UTF-8 bytes"
        end

        {
          "name" => clean_name,
          "scope" => clean_scope,
          "description" => clean_desc,
          "content" => clean_content,
          "conversation_public_id" => presence(conversation_public_id),
          "workspace_public_id" => presence(workspace_public_id),
        }.compact
      end

      def presence(value)
        text = String.try_convert(value)&.strip.to_s
        text.empty? ? nil : text
      end
  end
end
