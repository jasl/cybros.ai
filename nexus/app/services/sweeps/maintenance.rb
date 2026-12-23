module Sweeps
  # Consolidated maintenance passes so personal/NAS servers enqueue one
  # recovery job and one hygiene job instead of dozens of per-minute cron rows.
  module Maintenance
    UNATTACHED_BLOB_GRACE = 2.days
    UNATTACHED_BLOB_BATCH = 500

    module_function

    def recover
      run_step("schedules_dispatch_due") do
        pass = Schedules::DispatchDue.call
        Schedules::DispatchDueJob.perform_later(*pass.cursor) if pass.more?
      end
      run_step("inputs_wake_due") do
        pass = Conversations::Inputs::WakeDue.call
        Conversations::Inputs::WakeDueJob.perform_later(*pass.cursor) if pass.more?
      end
      run_step("turns_converge") do
        pass = Conversations::Turns::Converge.call.value
        Conversations::Turns::ConvergeJob.perform_later(nil, { "cursors" => pass.cursor }) if pass.more?
      end
      run_step("runs_converge_terminal_steps") do
        pass = Runs::ConvergeTerminalSteps.call
        Runs::ConvergeTerminalStepsJob.perform_later(pass.cursor) if pass.more?
      end
      run_step("runs_schedule_sweep") do
        pass = Runs::ScheduleSweep.call
        Runs::ScheduleSweepJob.perform_later(*pass.cursor) if pass.more?
      end
      run_step("runs_park_timeouts") do
        pass = Runs::Parks::TimeoutSweep.call
        Runs::Parks::TimeoutSweepJob.perform_later(pass.cursor) if pass.more?
      end
      run_step("runs_drain_sweep") do
        pass = Runs::DrainSweep.call
        Runs::ConvergeTerminalStepsJob.perform_later if pass[:escalated].positive?
        Runs::DrainSweepJob.perform_later(pass.cursor) if pass.more?
      end
      run_step("runs_spawn_relay") do
        pass = Runs::Spawn::Relay.call
        Runs::Spawn::RelayJob.perform_later(nil, pass.cursor) if pass.more?
      end
      run_step("model_admit_queued") { ModelInvocations::AdmitQueuedWork.call }
      run_step("model_deadline_sweep") do
        pass = ModelInvocations::DeadlineSweep.call
        ModelInvocations::DeadlineSweepJob.perform_later(pass.cursor) if pass.more?
      end
      run_step("model_converge_post_cut") do
        pass = ModelInvocations::ConvergePostCut.call
        ModelInvocations::ConvergePostCutJob.perform_later(pass.cursor) if pass.more?
      end
      run_step("model_redrive_stalled") do
        pass = ModelInvocations::RedriveStalled.call
        ModelInvocations::RedriveStalledJob.perform_later(pass.cursor) if pass.more?
      end
      run_step("inference_converge_terminal_events") do
        pass = InferenceRequests::ConvergeTerminalEvents.call
        InferenceRequests::ConvergeTerminalEventsJob.perform_later({ "after_id" => pass.cursor }) if pass.more?
      end
      run_step("workspaces_sweep_transitions") do
        pass = Workspaces::SweepTransitions.call(budget: Workspaces::SweepTransitionsJob::BUDGET)
        Workspaces::SweepTransitionsJob.perform_later(pass.cursor) if pass.more?
      end
      run_step("users_stop_removed_agent_work") do
        pass = Users::StopAgentWork.call
        Users::StopAgentWorkJob.perform_later(nil, pass.cursor) if pass.more?
      end
      run_step("memory_collections_purge") do
        pass = MemoryCollections::Purge.call(batch: MemoryCollections::PurgeJob::BATCH)
        MemoryCollections::PurgeJob.perform_later(*pass.cursor) if pass.more?
      end
      run_step("provider_oauth_advance_due") do
        ModelProviders::CodexAuthorization::Sweeps.due(limit: 25).each do |session|
          ModelProviderOAuthSessions::AdvanceJob.perform_later(session.public_id)
        end
      end
      run_step("provider_oauth_sweep") do
        sweeps = ModelProviders::CodexAuthorization::Sweeps
        sweeps.seal_stale_dispatches(now: Time.current, limit: 100)
        sweeps.expire_closed_windows(now: Time.current, limit: 100)
      end
    end

    def reap_hygiene
      run_step("provider_oauth_refresh_due") do
        if ModelProviderCredential.refresh_due(
          provider_id: ModelProviders::CodexAuthorization::PROVIDER_ID, limit: 1, now: Time.current
        ).any?
          ModelProviderOAuthSessions::RefreshDueJob.perform_later
        end
      end
      run_step("provider_oauth_collect_terminal") do
        ModelProviderOAuthSessions::SweepJob.perform_later
      end
      run_step("model_usage_rollups_hourly") do
        ModelUsageRollups::HourlyJob.perform_later if ModelUsageRollups::BackfillHourly.call.more?
      end
      run_step("nexus_servers_reap") { NexusServer.reap_dead }
      run_step("sso_attempts_reap") { SsoAttempt.reap_expired }
      run_step("sessions_reap") { reap_sessions }
      run_step("member_recovery_reap") { MemberRecoveryAuthorization.reap }
      run_step("device_authorizations_reap") { DeviceAuthorization.reap }
      run_step("executors_converge") do
        pass = Executor.converge
        Executors::ConvergeJob.perform_later(*pass.cursor) if pass.more?
      end
      run_step("users_converge") do
        pass = User.converge
        Users::StopAgentWorkJob.perform_later if pass[:converged].positive?
        Users::ConvergeJob.perform_later(pass.cursor) if pass.more?
      end
      run_step("access_tokens_reap") { AccessToken.reap }
      run_step("refresh_tokens_reap") { RefreshToken.reap }
      run_step("refresh_token_families_reap") { RefreshTokenFamily.reap }
      run_step("idempotency_receipts_reap") { reap_receipts }
      run_step("memory_versions_reclaim") do
        pass = MemoryDocuments::ReclaimVersions.call
        MemoryDocuments::ReclaimVersionsJob.perform_later(pass.cursor) if pass.more?
      end
      run_step("content_uploads_sweep_unbound") do
        pass = ContentUpload.reap(batch: ContentUpload::REAP_BATCH_SIZE)
        ContentUploads::SweepUnboundJob.perform_later(*pass.cursor) if pass.more?
      end
      run_step("active_storage_unattached_blobs") do
        ActiveStorage::Blob.unattached
          .where(created_at: ..UNATTACHED_BLOB_GRACE.ago)
          .limit(UNATTACHED_BLOB_BATCH)
          .find_each(&:purge_later)
      end
      run_step("workspaces_collect") do
        pass = Workspaces::Collect.call(budget: Workspaces::CollectJob::BUDGET)
        Workspaces::CollectJob.perform_later(*pass.cursor) if pass.more?
      end
      run_step("inference_requests_reap") do
        pass = InferenceRequests::Reap.call(batch: InferenceRequests::ReapJob::BATCH)
        InferenceRequests::ReapJob.perform_later if pass.more?
      end
      run_step("conversations_reap") do
        pass = Conversations::Reap.call(batch: Conversations::ReapJob::BATCH).value
        Conversations::ReapJob.perform_later(*pass.cursor) if pass.more?
      end
      run_step("runs_reap") do
        pass = Runs::Reap.call(batch: Runs::ReapJob::BATCH)
        Runs::ReapJob.perform_later(*pass.cursor) if pass.more?
      end
      run_step("conversations_prune_details") do
        Account.where.not(execution_details_retention_days: nil).find_each do |account|
          %w[loops invocations].each do |kind|
            pass = Conversations::ExecutionDetails::Prune.call(
              account: account, batch: Conversations::PruneExecutionDetailsJob::BATCH, kind: kind
            )
            if pass.more?
              Conversations::PruneExecutionDetailsJob.perform_later(account.id, kind, *pass.cursor)
            end
          end
        end
      end
      run_step("event_items_reap") do
        reaped = EventItem.reap(batch: EventItems::ReapJob::BATCH)
        EventItems::ReapJob.perform_later if reaped == EventItems::ReapJob::BATCH
      end
    end

    def reap_sessions(fenced_after_id = 0)
      pass = Session.reap(fenced_after_id: fenced_after_id)
      Sessions::ReapJob.perform_later(pass.cursor) if pass.more?
    end

    def reap_receipts
      IdempotencyReceipt.reap
    end

    def run_step(name)
      yield
    rescue StandardError => error
      Rails.error.report(error, handled: true, severity: :error,
        context: { event: "maintenance_sweep_failed", sweep: name })
    end
  end
end
