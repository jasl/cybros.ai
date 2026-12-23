module RefreshToken::Convergence
  extend ActiveSupport::Concern

  BATCH_SIZE = 500
  ReapPhase = Data.define(:reaped, :scanned)

  class_methods do
    def converge(now: Time.current, batch_size: BATCH_SIZE, lapsed_after: nil, marker_after_id: nil)
      _ = marker_after_id
      pass = reap(now:, batch_size:, lapsed_after:)
      Sweeps::Pass.new(
        counts: { marked: 0, reaped: pass[:reaped], scanned: pass[:scanned] },
        cursor: [pass.cursor, nil],
        more: pass.more?
      )
    end

    def reap(now: Time.current, batch_size: BATCH_SIZE, lapsed_after: nil)
      evidence_cutoff = now - RefreshToken::EVIDENCE_RETENTION
      lapsed_before = now - RefreshTokenFamily::INACTIVITY_WINDOW - RefreshToken::POST_LAPSE_RETENTION

      revoked = reap_evidence(where(revoked_at: ..evidence_cutoff).order(:revoked_at, :id), batch_size)
      consumed = reap_evidence(where(consumed_at: ..evidence_cutoff).order(:consumed_at, :id), batch_size - revoked.scanned)
      lapsed, window, lapsed_cursor = reap_lapsed_families(
        lapsed_before: lapsed_before, after: lapsed_after,
        remaining: batch_size - revoked.scanned - consumed.scanned
      )
      scanned = revoked.scanned + consumed.scanned + window.length

      Sweeps::Pass.new(
        counts: { reaped: revoked.reaped + consumed.reaped + lapsed, scanned: scanned },
        cursor: lapsed_cursor,
        more: batch_size.positive? && scanned == batch_size
      )
    end

    private

      def reap_evidence(scope, remaining)
        return ReapPhase.new(reaped: 0, scanned: 0) unless remaining.positive?

        window = scope.limit(remaining).pluck(:id)
        ReapPhase.new(reaped: where(id: window).delete_all, scanned: window.length)
      end

      def reap_lapsed_families(lapsed_before:, after:, remaining:)
        return [0, [], after] if after == false || !remaining.positive?

        scope = RefreshTokenFamily.where(last_used_at: ..lapsed_before)
        if after
          scope = scope.where(
            "(refresh_token_families.last_used_at, refresh_token_families.id) > (?, ?)",
            Time.zone.iso8601(after.first), after.last
          )
        end
        window = scope.order(:last_used_at, :id).limit(remaining)
          .pluck(:last_used_at, :id)
          .map { |last_used_at, id| [last_used_at.iso8601(6), id] }

        deleted = where(
          refresh_token_family_id: window.map(&:last),
          consumed_at: nil, superseded_by_id: nil
        ).delete_all
        cursor = window.length == remaining ? window.last : false
        [deleted, window, cursor]
      end
  end
end
