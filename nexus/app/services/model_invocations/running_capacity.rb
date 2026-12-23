module ModelInvocations
  # Occupancy counted from the running set with a +1 interactive burst slot:
  # background work (schedules, passive/bot triggers, subagents) stops at
  # USER_BACKGROUND_LIMIT while interactive human work can use the reserved +1 slot.
  module RunningCapacity
    USER_ACTIVE_LIMIT = 16
    INTERACTIVE_RESERVE = 1
    USER_BACKGROUND_LIMIT = USER_ACTIVE_LIMIT - INTERACTIVE_RESERVE

    class << self
      def available?(provider_id:, workload:, payer_id:, priority: 1, catalog: ModelCatalog.current)
        payer_limit = priority.to_i.positive? ? USER_ACTIVE_LIMIT : USER_BACKGROUND_LIMIT
        running_for(provider_id).count <
          ModelCatalog.provider_concurrency_limit(provider_id, snapshot: catalog) &&
          running_for(provider_id, workload: workload).count <
            ModelCatalog.provider_concurrency_limit(
              provider_id, workload: workload, snapshot: catalog
            ) &&
          running_for_payer(payer_id).count < payer_limit
      end

      private

        def running_for_payer(payer_id)
          ModelInvocation.where(
            status: "running", creating_user_id: User.billed_to(payer_id).select(:id)
          )
        end

        def running_for(provider_id, workload: nil)
          scope = ModelInvocation.where(status: "running", provider_id: provider_id)
          workload ? scope.where(workload: workload) : scope
        end
    end
  end
end
