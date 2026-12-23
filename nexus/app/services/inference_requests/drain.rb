module InferenceRequests
  # Leaves-first teardown shared by the Workspace collector and the InferenceRequest
  # reaper, so neither carries its own copy of the order. Who may die is
  # the caller's question; this answers only how.
  class Drain
    def self.call(...) = new(...).call

    def initialize(inference_request_ids:)
      @inference_request_ids = inference_request_ids
    end

    # Each aggregate gets its own transaction. This preserves atomic teardown
    # without turning a scheduled run's aggregate budget into one transaction
    # whose row count is budget times the bounded content fan-out.
    def call
      @inference_request_ids.sum { |inference_request_id| drain(inference_request_id) }
    end

    private

      def drain(inference_request_id)
        ApplicationRecord.transaction do
          # Scans are unlocked and the two callers may overlap, so the
          # immutable owner is the claim lock.
          inference_request = InferenceRequest.lock.find_by(id: inference_request_id)
          next 0 unless inference_request

          # Both owners' bodies join one set. Body deletion lets the database
          # cascade its entries and upload joins; fragments remain available
          # for the age-gated orphan reaper.
          invocation_ids = ModelInvocation.where(inference_request_id: inference_request.id)
            .order(:id).lock.pluck(:id)
          ContentBody.delete_bodies(
            ContentBody.where(inference_request_id: inference_request.id)
              .or(ContentBody.where(model_invocation_id: invocation_ids))
          )

          EventItem.where(host_type: "InferenceRequest", host_id: inference_request.id).delete_all
          Event.where(host_type: "InferenceRequest", host_id: inference_request.id).delete_all
          EventCursor.where(host_type: "InferenceRequest", host_id: inference_request.id).delete_all

          ModelUsageSummary.where(
            subject_kind: ModelUsageSummary::SUBJECT_KINDS.fetch(:inference_request),
            subject_id: inference_request.id
          ).delete_all

          ModelInvocation.purge_output_files_later(invocation_ids)

          ModelInvocationAttempt.where(model_invocation_id: invocation_ids).delete_all
          ModelInvocation.where(id: invocation_ids).delete_all
          IdempotencyReceipt.where(host_type: "InferenceRequest", host_id: inference_request.id).delete_all
          InferenceRequest.where(id: inference_request.id).delete_all
        end
      end
  end
end
