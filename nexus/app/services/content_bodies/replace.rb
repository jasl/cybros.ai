module ContentBodies
  class Replace
    Result = Data.define(:body, :refusal) do
      def self.accepted(body) = new(body: body, refusal: nil)
      def self.refused(refusal) = new(body: nil, refusal: refusal)

      def accepted? = refusal.nil?
    end

    COMPOSED_ROLE = "request".freeze

    def self.call(...) = new(...).call

    def self.call_locked(...) = new(...).call(owner_locked: true)

    def self.archive(owner:, role:, entries:, uploads: [], readable_text: nil)
      new(owner: owner, role: role, entries: entries, uploads: uploads,
        readable_text: readable_text, seal: true, composed: true).send(:create_and_seal)
    end

    def initialize(owner:, role:, entries:, uploads: [], seal: false, readable_text: nil,
                   composed: false, prefix_source: nil)
      @owner = owner
      @role = role
      @entries = entries
      @uploads = uploads
      @seal = seal
      @given_readable_text = readable_text
      @composed = composed || role == COMPOSED_ROLE
      @prefix_source = prefix_source
    end

    def call(owner_locked: false)
      refusal = bound_refusal
      return Result.refused(refusal) if refusal
      return create_and_seal if @seal

      if owner_locked
        replace_body(find_or_create_body)
      else
        ApplicationRecord.transaction(requires_new: true) do
          replace_body(locked_body)
        end
      end
    end

    private

      def create_and_seal
        now = Time.current
        prefix_id, p_offset, p_length, depth, head_entries, tail_entries = resolve_prefix_delta
        body = begin
          @owner.content_bodies.create!(
            account: @owner.account,
            role: @role,
            prefix_body_id: prefix_id,
            prefix_offset: p_offset,
            prefix_length: p_length,
            chain_depth: depth,
            head_entries: head_entries,
            entries: tail_entries,
            readable_text: readable_text,
            byte_size: byte_size,
            sealed_at: now
          )
        rescue ActiveRecord::InvalidForeignKey
          @owner.content_bodies.create!(
            account: @owner.account,
            role: @role,
            prefix_body_id: nil,
            prefix_offset: 0,
            prefix_length: 0,
            chain_depth: 0,
            head_entries: [],
            entries: @entries,
            readable_text: readable_text,
            byte_size: byte_size,
            sealed_at: now
          )
        end
        body.cache_entry_payloads(@entries)
        insert_uploads(body)
        Result.accepted(body)
      end

      def resolve_prefix_delta
        source = @prefix_source
        if source && source.sealed? && source.input_id.nil? &&
           source.account_id == @owner.account_id &&
           source.chain_depth < ContentBody::MAX_PREFIX_DEPTH
          base = source.entry_payloads
          if base.any?
            if @entries.length >= base.length && @entries.first(base.length) == base
              return [source.id, 0, base.length, source.chain_depth + 1, [], @entries.drop(base.length)]
            end

            b_off, t_off, len = longest_shared_slice(base, @entries)
            if len >= 2 && (len * 2 >= @entries.length || len >= 6)
              return [
                source.id, b_off, len, source.chain_depth + 1,
                @entries.first(t_off), @entries.drop(t_off + len),
              ]
            end
          end
        end

        [nil, 0, 0, 0, [], @entries]
      end

      def longest_shared_slice(base, target)
        positions = Hash.new { |h, k| h[k] = [] }
        base.each_with_index { |entry, idx| positions[entry] << idx }

        best_b = 0
        best_t = 0
        best_len = 0
        t_idx = 0
        while t_idx < target.length
          candidates = positions[target[t_idx]]
          if candidates.empty?
            t_idx += 1
            next
          end

          max_step = 1
          candidates.each do |b_idx|
            next if base.length - b_idx <= best_len || target.length - t_idx <= best_len

            len = 1
            while (t_idx + len < target.length) && (b_idx + len < base.length) &&
                  (target[t_idx + len] == base[b_idx + len])
              len += 1
            end
            if len > best_len
              best_len = len
              best_b = b_idx
              best_t = t_idx
            end
            max_step = len if len > max_step
          end
          t_idx += max_step
        end
        [best_b, best_t, best_len]
      end

      def locked_body
        @owner.with_lock { find_or_create_body }
      end

      def find_or_create_body
        @owner.content_bodies.find_by(role: @role) ||
          @owner.content_bodies.create!(account: @owner.account, role: @role)
      end

      def replace_body(body)
        return Result.refused(:body_sealed) if body.sealed?

        replace_uploads(body)
        body.update!(entries: @entries, readable_text: readable_text, byte_size: byte_size)
        body.cache_entry_payloads(@entries)
        Result.accepted(body)
      end

      def replace_uploads(body)
        ContentBodyUpload.where(content_body: body).delete_all
        insert_uploads(body)
      end

      def insert_uploads(body)
        rows = @uploads.uniq(&:id).map do |upload|
          { content_body_id: body.id, content_upload_id: upload.id }
        end
        ContentBodyUpload.insert_all!(rows) if rows.any?
        body.association(:content_body_uploads).reset
        body.association(:content_uploads).reset
      end

      def byte_size
        return @given_readable_text.bytesize unless @given_readable_text.nil?

        text = readable_text.presence
        return text.bytesize if text
        return 0 if @entries.empty?

        measured.bytes + @entries.length - 1
      end

      def measured
        @measured ||= Measure.call(@entries)
      end

      def readable_text
        return @given_readable_text unless @given_readable_text.nil?
        return @readable_text if defined?(@readable_text)

        texts = @entries.filter_map { |entry| entry["text"] }
        @readable_text = texts.empty? ? nil : texts.join("\n")
      end

      def bound_refusal
        unless Nexus::SizeBounds.count_within?(:body_entry_count_bound, @entries.length)
          return Nexus::SizeBounds::COUNT_REJECTION
        end
        unless Nexus::SizeBounds.count_within?(:body_upload_count_bound, @uploads.length)
          return Nexus::SizeBounds::COUNT_REJECTION
        end
        return measured.refusal unless measured.within_bound?
        if !@composed && !Nexus::SizeBounds.bytes_within?(:body_upload_bytes_bound, upload_bytes)
          return Nexus::SizeBounds::REJECTION
        end

        nil
      rescue Nexus::CanonicalJson::UnsupportedNumber
        :unsupported_number
      rescue Nexus::CanonicalJson::UnsupportedText
        :unsupported_text
      rescue Nexus::CanonicalJson::UnsupportedValue
        :unsupported_value
      end

      def upload_bytes
        @uploads.sum(&:byte_size)
      end
  end
end
