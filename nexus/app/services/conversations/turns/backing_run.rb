module Conversations
  module Turns
    module BackingRun
      module_function

      def create(conversation:, variant:, creating_user:, steps:, tip:, approval_mode:, approval_rules:, memory_context:,
                 seed_body: nil, seed_uploads: [], seed_source: nil, prompt_mechanism: nil,
                 authored_steps: nil, append_key: nil,
                 lifecycle_hooks: variant.turn.answering_user.lifecycle_hooks,
                 conversation_reach: conversation.effective_conversation_reach(execution_configuration: variant.turn.answering_user))
        raise ArgumentError, "seed_body and seed_source are two spellings of one seed" if seed_body && seed_source

        variant.update!(memory_context: memory_context) unless variant.memory_context == memory_context
        run = Run.create!(
          workspace: conversation.workspace,
          creating_user: creating_user,
          variant: variant,
          prompt_mechanism: prompt_mechanism,
          approval_mode: approval_mode,
          approval_rules: approval_rules.presence,
          lifecycle_hooks: lifecycle_hooks,
          conversation_reach: conversation_reach,
          billing_subject_key: conversation.billing_subject_key,
        )
        run.create_event_cursor!(account: run.account)
        seeded = Runs::Tasks::Append.call(Runs::Tasks::Append::Command.kernel(
          run: run, steps: steps, tip: tip, origin: "kernel"
        ))
        return Outcome.refused(seeded.outcome) unless seeded.applied?

        if authored_steps.present?
          appended = Runs::Tasks::Append.call_locked(Runs::Tasks::Append::Command.authored(
            run: run, steps: authored_steps, idempotency_key: append_key, creator: creating_user
          ))
          return Outcome.refused(appended.outcome) unless appended.applied?
        end

        seed_node = run.tasks.find_by!(node_key: steps.first.key)
        if seed_source
          ContentBodies::CloneSealed.call(source: seed_source, owner: seed_node, role: "input")
        elsif seed_body
          prefix_source = ContentBodies::PrefixCandidate.for_conversation(
            conversation, before_position: variant.turn.position
          )
          request = ContentBodies::Replace.call(
            owner: seed_node, role: "input",
            entries: Nexus::InputEntries.for(seed_body),
            uploads: seed_uploads, composed: true,
            seal: true,
            prefix_source: prefix_source
          )
          return Outcome.refused(request.refusal) unless request.accepted?
        end

        Runs::Transition.run(run, status: "running", started_at: Time.current)
        Outcome.accepted(run)
      end
    end
  end
end
