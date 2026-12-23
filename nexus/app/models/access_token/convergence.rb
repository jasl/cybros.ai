module AccessToken::Convergence
  extend ActiveSupport::Concern

  BATCH_SIZE = 500
  ReapPhase = Data.define(:reaped, :scanned)

  class_methods do
    def converge(now: Time.current, batch_size: BATCH_SIZE, marker_after_id: nil)
      _ = marker_after_id
      pass = reap_batch(now:, batch_size:)
      Sweeps::Pass.new(
        counts: { marked: 0, reaped: pass[:reaped], scanned: pass[:scanned] },
        cursor: nil,
        more: pass.more?
      )
    end

    def reap(now: Time.current, batch_size: BATCH_SIZE)
      reap_batch(now:, batch_size:)[:reaped]
    end

    private

      def reap_batch(now:, batch_size:)
        return Sweeps::Pass.new(counts: { reaped: 0, scanned: 0 }, more: false) unless batch_size.positive?

        cutoff = now - AccessToken::REAP_RETENTION
        revoked = reap_before(where(revoked_at: ..cutoff).order(:revoked_at, :id), batch_size)
        expired = reap_before(where(expires_at: ..cutoff).order(:expires_at, :id), batch_size - revoked.scanned)
        scanned = revoked.scanned + expired.scanned

        Sweeps::Pass.new(
          counts: { reaped: revoked.reaped + expired.reaped, scanned: scanned },
          more: scanned == batch_size
        )
      end

      def reap_before(scope, remaining)
        return ReapPhase.new(reaped: 0, scanned: 0) unless remaining.positive?

        window = scope.limit(remaining).pluck(:id)
        ReapPhase.new(reaped: where(id: window).delete_all, scanned: window.length)
      end
  end
end
