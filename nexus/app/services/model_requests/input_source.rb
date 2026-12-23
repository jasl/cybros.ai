module ModelRequests
  module InputSource
    class << self
      def accepted_body(invocation)
        body_for(invocation, "request")
      end

      def accepted_entry_payloads(invocation)
        invocation.content_bodies.find_by(role: "request")&.entry_payloads || []
      end

      def streams?(profile) = profile.streams?

      def request_input(invocation:, source:, profile:)
        Nexus::ModelRequestInput.from_invocation(
          invocation: invocation, profile: profile,
          generation_config: Nexus::EffectiveGenerationConfig.from_h(
            invocation.request_options.except(*Build::RESERVED_REQUEST_FACTS, Build::SERVICE_TIER_FACT,
              Build::PROMPT_CACHE_FACT)
          ),
          input: Nexus::InputEntries.from(
            entries: source.entry_payloads,
            workload: invocation.workload
          ),
          stream: streams?(profile)
        )
      end

      private

        def body_for(owner, role)
          owner.content_bodies
            .includes(content_uploads: { file_attachment: :blob })
            .find_by(role: role)
        end
    end
  end
end
