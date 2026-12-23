module Users
  class EraseRemoved
    Result = Data.define(:erased, :pending)

    def self.call(...) = new(...).call

    def initialize(account:)
      @account = account
    end

    def call
      erased = 0
      pending = 0
      @account.users.members.where(kind: :agent, status: :removed).find_each(order: :asc) do |agent|
        outcome = agent.with_lock do
          if Users::StopAgentWork.pending?(user_id: agent.id)
            :work_pending
          else
            agent.erase
          end
        end
        case outcome
        when :erased then erased += 1
        when :work_pending then pending += 1
        else nil
        end
      end
      Result.new(erased: erased, pending: pending)
    end
  end
end
