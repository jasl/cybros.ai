module Users
  class UpdateCostLimit
    Result = Data.define(:outcome, :user) do
      def updated? = outcome == :updated
    end

    def self.call(...) = new(...).call

    def initialize(user:, cost_limit:, cost_limit_period: nil)
      @user = user
      @raw_limit = cost_limit
      @period = cost_limit_period
    end

    def call
      return Result.new(outcome: :not_active, user: @user) if @user.removed?

      normalized_limit = @raw_limit.to_s.strip.empty? ? nil : @raw_limit.to_s.strip
      normalized_period = @period.nil? ? @user.cost_limit_period : @period.to_s.strip

      @user.with_lock do
        return Result.new(outcome: :not_active, user: @user) if @user.removed?

        @user.cost_limit = normalized_limit
        @user.cost_limit_period = normalized_period
        if @user.save
          Result.new(outcome: :updated, user: @user)
        elsif @user.errors.of_kind?(:cost_limit, :cost_unit_unconfigured)
          Result.new(outcome: :cost_unit_unconfigured, user: @user)
        else
          Result.new(outcome: :validation_failed, user: @user)
        end
      end
    end
  end
end
