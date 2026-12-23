module RefreshTokenFamily::Convergence
  extend ActiveSupport::Concern

  BATCH_SIZE = 500
  REAP_CURSOR_START = [nil, 0].freeze
  SweepBatch = Data.define(:changed, :scanned, :cursor)

  class_methods do
    def converge(now: Time.current, batch_size: BATCH_SIZE, marker_after_id: nil, reap_after: REAP_CURSOR_START)
      _ = marker_after_id
      batch = reap_batch(now:, batch_size:, after: reap_after)
      Sweeps::Pass.new(
        counts: { marked: 0, reaped: batch.changed, scanned: batch.scanned },
        cursor: [nil, batch.cursor],
        more: batch_size.positive? && !batch.cursor.nil?
      )
    end

    def reap(now: Time.current, batch_size: BATCH_SIZE)
      reap_batch(now:, batch_size:, after: REAP_CURSOR_START).changed
    end

    private

      def reap_batch(now:, batch_size:, after:)
        return SweepBatch.new(changed: 0, scanned: 0, cursor: nil) if after.nil?
        return SweepBatch.new(changed: 0, scanned: 0, cursor: after) unless batch_size.positive?

        lapsed_before = now - RefreshTokenFamily::INACTIVITY_WINDOW - RefreshToken::POST_LAPSE_RETENTION
        source = where(last_used_at: ..lapsed_before)
        if after.first
          source = source.where(
            "(refresh_token_families.last_used_at, refresh_token_families.id) > (?, ?)",
            Time.zone.iso8601(after.first), after.last
          )
        end
        window = source.order(:last_used_at, :id).limit(batch_size)
          .pluck(:last_used_at, :id)
          .map { |last_used_at, id| [last_used_at.iso8601(6), id] }

        reaped = where(id: window.map(&:last), last_used_at: ..lapsed_before)
          .where.missing(:refresh_tokens, :access_tokens)
          .delete_all
        SweepBatch.new(
          changed: reaped,
          scanned: window.length,
          cursor: window.length == batch_size ? window.last : nil
        )
      end
  end
end
