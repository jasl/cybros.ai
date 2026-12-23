module ModelInvocations
  # Event-driven wake for admitted and canceled invocations.
  module Wake
    NOTIFY_CHANNEL = ModelInvocation::NOTIFY_CHANNEL
    ADMIT_SIGNAL = ModelInvocation::ADMIT_SIGNAL
    CUT_SIGNAL = ModelInvocation::CUT_SIGNAL

    class << self
      def after_commit_batch(attempts:, enqueue_fallback: Rails.env.test?)
        return 0 if attempts.empty?

        notify_runner_after_commit
        if enqueue_fallback
          ActiveJob.perform_all_later(attempts.map { |attempt| RunJob.new(attempt.public_id) })
        end
        attempts.length
      end

      def notify_cut_after_commit
        notify_runner_after_commit(CUT_SIGNAL)
      end

      def notify_runner_after_commit(signal = ADMIT_SIGNAL)
        ModelInvocation.notify_runner_after_commit(signal)
      end
    end
  end
end
