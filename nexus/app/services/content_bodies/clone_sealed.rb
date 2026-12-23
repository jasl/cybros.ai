module ContentBodies
  class CloneSealed
    CHAINABLE_ROLES = %w[request input].freeze

    def self.call(...) = new(...).call

    def initialize(source:, owner:, role:)
      @source = source
      @owner = owner
      @role = role
    end

    def call
      full_payloads = @source.entry_payloads
      chainable = @source.input_id.nil? &&
        CHAINABLE_ROLES.include?(@role) &&
        full_payloads.any? &&
        @source.chain_depth < ContentBody::MAX_PREFIX_DEPTH

      body = @owner.content_bodies.create!(
        account: @owner.account,
        role: @role,
        prefix_body_id: (chainable ? @source.id : nil),
        prefix_offset: 0,
        prefix_length: (chainable ? full_payloads.length : 0),
        chain_depth: (chainable ? @source.chain_depth + 1 : 0),
        head_entries: [],
        entries: (chainable ? [] : full_payloads),
        readable_text: @source.readable_text,
        byte_size: @source.byte_size,
        sealed_at: Time.current
      )
      body.cache_entry_payloads(full_payloads)
      copy_uploads(body)
      body
    end

    private

      def copy_uploads(body)
        rows = @source.content_body_uploads.pluck(:content_upload_id).map do |upload_id|
          { content_body_id: body.id, content_upload_id: upload_id }
        end
        ContentBodyUpload.insert_all!(rows) if rows.any?
      end
  end
end
