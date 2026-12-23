module Users
  # Physical reclamation of terminal erasure tombstones and the historical
  # work that still names them. Erasure keeps the attribution row; this
  # collector removes the Agent's created containers and work leaves-first
  # through the same teardown owners the retention sweeps use, then the row
  # itself with its owned credentials, executors, connections, documents,
  # and stores. A row a surviving aggregate still pins (a fork descendant,
  # a link's input, a Human's turn) refuses through its foreign key and the
  # tombstone waits for that aggregate's own drain. Level-triggered:
  # re-running is the retry.
  class CollectErased
    Result = Data.define(:collected, :pending)

    MEMORY_BATCH = 500
    WORKSPACE_BUDGET = 1_000

    def self.call(...) = new(...).call

    def call
      collected = 0
      pending = 0
      User.where.not(erased_at: nil).find_each(order: :asc) do |user|
        drain_historical_work(user)
        if collect(user)
          collected += 1
        else
          pending += 1
        end
      end
      Result.new(collected: collected, pending: pending)
    end

    private

      def drain_historical_work(user)
        drain_created_workspaces(user)
        drain_related_conversations(user)
        drain_created_runs(user)
        safely do
          InferenceRequests::Drain.call(
            inference_request_ids: InferenceRequest.where(creating_user_id: user.id).order(:id).pluck(:id)
          )
        end
        drain_created_schedules(user)
        drain_leftover_invocations(user)
        drain_created_uploads(user)
        drain_leaf_rows(user)
      end

      # The Agent's own containers first: the workspace collector's stages
      # take everything inside, conversations and loops included, with the
      # retention gate shortened to now — the operator's run is the clock.
      def drain_created_workspaces(user)
        Workspace.where(creator_id: user.id).order(:id).each do |workspace|
          next unless tombstone_workspace(workspace)

          loop do
            pass = Workspaces::Collect.call(
              budget: WORKSPACE_BUDGET, cutoff: Time.current, only_ids: [workspace.id]
            )
            break unless pass.more?
          end
        end
      end

      # The sanctioned lifecycle edge, driven by the Workspace's own Human
      # owner, then the deleting → deleted convergence step; an owner who
      # can no longer manage it, or work still settling, leaves the
      # container for a later run.
      def tombstone_workspace(workspace)
        return true if workspace.deleted?

        accepted = workspace.deleting? ||
          Workspaces::Delete.call(
            workspace: workspace, by: workspace.owner, lock_version: workspace.lock_version
          ).outcome == :accepted
        return false unless accepted

        Workspaces::CompleteTransition.call(workspace: workspace.reload)
        workspace.deleted?
      end

      # Conversations the Agent created or answers, descendants first so a
      # fork tree drains without tripping its own ancestry pins. Hosted
      # loops, turns, inputs, schedules, and links ride the teardown.
      def drain_related_conversations(user)
        Conversation
          .where(creating_user_id: user.id)
          .or(Conversation.where(answering_user_id: user.id))
          .order(id: :desc)
          .pluck(:id)
          .each { |id| drain_conversation(id) }
      end

      def drain_conversation(id)
        Conversation.transaction(requires_new: true) do
          locked = Conversation.lock.find_by(id: id)
          next if locked.nil?

          drain_memory(locked)
          Conversations::Reap.destroy_aggregate(locked)
        end
      rescue ActiveRecord::StatementInvalid, ActiveRecord::RecordNotDestroyed
        nil
      end

      # Standalone loops the conversation stage did not host. The stop
      # commits before the teardown, mirroring the workspace collector: a
      # standalone loop is its own narration host at that commit.
      def drain_created_runs(user)
        Run.where(creating_user_id: user.id).order(id: :desc).pluck(:id).each do |id|
          drain_run(id)
        end
      end

      def drain_run(id)
        stop_run(id)
        Run.transaction(requires_new: true) do
          locked = Run.lock.find_by(id: id)
          next if locked.nil?

          Runs::Reap.destroy_aggregate(locked)
        end
      rescue ActiveRecord::StatementInvalid, ActiveRecord::RecordNotDestroyed
        nil
      end

      def stop_run(id)
        Run.transaction(requires_new: true) do
          locked = Run.lock.find_by(id: id)
          Runs::Stop.stop_now(locked) if locked && !locked.terminal?
        end
      end

      # Schedules the Agent authored on conversations that outlive it.
      def drain_created_schedules(user)
        Schedule.where(creating_user_id: user.id)
          .or(Schedule.where(answering_user_id: user.id))
          .find_each { |schedule| safely { schedule.destroy! } }
      end

      # Settled invocations a surviving aggregate (a Human loop's selected
      # task, another principal's request) still pins stay behind their
      # foreign keys and hold the tombstone pending.
      def drain_leftover_invocations(user)
        safely do
          ModelInvocations::DrainSettled.call(
            ModelInvocation.where(creating_user_id: user.id)
              .where.not(status: ModelInvocation::NONTERMINAL_STATUSES)
          )
        end
      end

      # Uploads the Agent or its executors staged. A body still joining an
      # upload refuses through the RESTRICT FK and keeps it for a later run.
      def drain_created_uploads(user)
        ContentUpload.where(creating_user_id: user.id)
          .or(ContentUpload.where(creating_executor_id: Executor.where(agent_id: user.id).select(:id)))
          .find_each { |upload| safely { upload.destroy! } }
      end

      # Leaf rows no aggregate owns. Each deletion stands alone: one
      # refusal never blocks the others, and the final destroy arbitrates.
      def drain_leaf_rows(user)
        safely { ConversationAccessEntry.where(user_id: user.id).delete_all }
        safely { OutboxMessage.where(creating_user_id: user.id).delete_all }
        safely { IdempotencyReceipt.where(acting_user_id: user.id).delete_all }
        safely do
          DeviceAuthorization.where(user_id: user.id)
            .or(DeviceAuthorization.where(connected_by_id: user.id))
            .find_each(&:destroy!)
        end
        safely do
          ModelProviderOAuthSession.where(issuing_user_id: user.id).find_each(&:destroy!)
        end
        safely do
          ConversationLink.where(first_agent_id: user.id)
            .or(ConversationLink.where(second_agent_id: user.id))
            .find_each(&:destroy!)
        end
        drain_speakers(user)
      end

      # Speaker memory hangs off the Agent's user anchor with the speaker
      # tag, so the user drain must empty it before the roster row can go.
      def drain_speakers(user)
        safely do
          drain_memory(user)
          Speaker.where(user_id: user.id).find_each(&:destroy!)
        end
      end

      def collect(user)
        User.transaction(requires_new: true) do
          locked = User.lock.find_by(id: user.id)
          next false if locked.nil?

          drain_memory(locked)
          locked.destroy!
          true
        end
      rescue ActiveRecord::StatementInvalid, ActiveRecord::RecordNotDestroyed
        # The FK set is the final drain gate: whatever still names this
        # user means an owning cleanup has not finished. Roll back and
        # rediscover on a later run.
        false
      end

      def drain_memory(owner)
        loop do
          break if MemoryCollections::Drain.call(owner: owner, budget: MEMORY_BATCH) < MEMORY_BATCH
        end
      end

      # The savepoint keeps a refused statement from poisoning whatever
      # transaction the caller is already inside.
      def safely
        ApplicationRecord.transaction(requires_new: true) { yield }
      rescue ActiveRecord::StatementInvalid, ActiveRecord::RecordNotDestroyed
        nil
      end
  end
end
