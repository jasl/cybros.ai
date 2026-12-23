module AgentAPI
  class ExecutionExport < DiagnosticExport
    include Tasks

    private

      def steers(body_id, correlations)
        payloads = read { ContentBody.find_by(id: body_id)&.entry_payloads || [] }
        payloads.each_with_index do |payload, position|
          yield envelope("steer", **correlations, position: position, steer: payload)
        end
      end

      def request_projections(invocation_ids)
        invocations = ModelInvocation.where(id: invocation_ids).to_a
        bodies = ContentBody.where(model_invocation_id: invocation_ids, role: "request")
          .index_by(&:model_invocation_id)
        ContentBody.preload_prefix_chains(bodies.values)
        invocations.to_h do |invocation|
          entries = bodies[invocation.id]&.entry_payloads || []
          [invocation.id, { model_invocation_public_id: invocation.public_id,
            request: AgentAPI::SealedRequestPresenter.call(invocation, entries: entries).fetch(:request) }]
        end
      end
  end
end
