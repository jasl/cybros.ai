module Rho
  # Reopened by `rho/env.rb`, which holds the loop itself.
  module Env
    # THE CLAIMANT'S ASK FOR MORE TIME, timed (executor.md "Extend"). A handler with no clamp of its own — a
    # tools provider's — is extended ONCE AT HALF
    # ITS PARK and again at each half while it runs: ask early enough that
    # a refused or slow ask still leaves the clamp its headroom, late enough
    # that a handler that finishes never asks at all. A tool that clamps
    # itself (bash) is never given one of these.
    #
    # Terminal semantic refusals stop the asking immediately; transient
    # transport/5xx/429 failures retry with bounded backoff while headroom
    # remains before the active handler clamp.
    class DeadlineExtension
      RETRY_SECONDS = 2.0
      SUBMIT_HEADROOM_SECONDS = 15.0

      Retry = Data.define(:delay)

      attr_reader :due_at, :deadline_at, :park_until

      def initialize(park_seconds:, deadline_at:, clock:, &request)
        raise ArgumentError, "park_seconds must be positive" unless park_seconds.positive?

        now = clock.call
        @deadline_at = deadline_at
        @clock = clock
        @request = request
        @park_until = now + park_seconds
        @clamp_until = now + [park_seconds - [SUBMIT_HEADROOM_SECONDS, park_seconds / 4.0].min, 0.0].max
        @due_at = now + (park_seconds / 2.0)
        @stopped = false
      end

      def stopped? = @stopped

      def due?(now = @clock.call) = !@stopped && now >= @due_at

      # Seconds until the next ask; nil once the asking stopped.
      def wait(now = @clock.call)
        return nil if @stopped

        [@due_at - now, 0.0].max
      end

      # Asks once. Answers the new handler deadline, or nil — and re-arms at
      # half the remaining grant (or schedules a bounded transient retry if
      # headroom remains before the current clamp).
      def call
        return nil if @stopped

        answer = @request.call
        case answer
        in nil
          @stopped = true
          nil
        in Retry(delay:)
          now = @clock.call
          wait_seconds = [delay.to_f, 0.1].max
          if now + wait_seconds < @clamp_until
            @due_at = now + wait_seconds
          else
            @stopped = true
          end
          nil
        in [deadline, deadline_at, park]
          now = @clock.call
          @deadline_at = deadline_at
          granted = [park.to_f, 0.0].max
          @park_until = now + granted
          @clamp_until = deadline || Float::INFINITY
          @due_at = now + (granted / 2.0)
          deadline
        end
      end
    end
  end
end
