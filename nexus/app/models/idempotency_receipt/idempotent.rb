class IdempotencyReceipt
  class Idempotent
    Success = Data.define(:status, :body, :host, :workspace) do
      def initialize(status:, body:, host: nil, workspace: nil)
        super
      end
    end

    Result = Data.define(:outcome, :response, :receipt, :refusal) do
      class << self
        def executed(response) = new(outcome: :executed, response: response, receipt: nil, refusal: nil)
        def replayed(receipt) = new(outcome: :replayed, response: nil, receipt: receipt, refusal: nil)
        def mismatched(receipt) = new(outcome: :mismatched, response: nil, receipt: receipt, refusal: nil)
        def refused(refusal) = new(outcome: :refused, response: nil, receipt: nil, refusal: refusal)
      end
    end

    def self.call(**scope, &command) = new(**scope).call(&command)

    def initialize(account:, acting_user:, operation:, idempotency_key:, request_digest:, workspace: nil, host: nil)
      @account = account
      @acting_user = acting_user
      @operation = operation.to_s
      @idempotency_key = idempotency_key
      @request_digest = request_digest
      @workspace = workspace
      @host = host
    end

    def call(&command)
      existing = current_receipt
      existing ? settled(existing) : execute(&command)
    end

    private

      def execute
        response = nil
        refusal = nil
        ApplicationRecord.transaction do
          product = yield
          case product
          when Success
            response = product
            persist_receipt(product)
          else
            refusal = product
          end
        end

        if refusal
          winner = current_receipt
          winner ? settled(winner) : Result.refused(refusal)
        else
          Result.executed(response)
        end
      rescue ActiveRecord::RecordNotUnique
        settle_race_loser
      rescue ActiveRecord::RecordInvalid => error
        raise unless error.record == @pending_receipt && error.record.errors.of_kind?(:idempotency_key, :taken)

        settle_race_loser
      end

      def settle_race_loser
        @host&.reload
        winner = current_receipt
        raise unless winner

        settled(winner)
      end

      def settled(receipt)
        receipt.request_digest == @request_digest ? Result.replayed(receipt) : Result.mismatched(receipt)
      end

      def current_receipt
        scope = lookup_scope
        scope.older_than(IdempotencyReceipt::RETENTION).delete_all
        scope.first
      end

      def lookup_scope
        if @operation.in?(%w[input_create fork regeneration schedule_create link_create]) && @host.nil?
          raise ArgumentError, "#{@operation} needs its host"
        end
        key = IdempotencyReceipt.scope_key_for(
          operation: @operation,
          account_id: @account.id,
          workspace_id: @workspace&.id,
          acting_user_id: @acting_user&.id,
          host_type: @host&.class&.base_class&.name,
          host_id: @host&.id
        )
        IdempotencyReceipt.where(scope_key: key, idempotency_key: @idempotency_key)
      end

      def persist_receipt(product)
        resolved_workspace = @workspace || product.workspace
        resolved_host = @host || product.host
        key = IdempotencyReceipt.scope_key_for(
          operation: @operation,
          account_id: @account.id,
          workspace_id: resolved_workspace&.id,
          acting_user_id: @acting_user&.id,
          host_type: @host&.class&.base_class&.name,
          host_id: @host&.id
        )
        @pending_receipt = IdempotencyReceipt.new(
          account: @account,
          workspace: resolved_workspace,
          host: resolved_host,
          acting_user: @acting_user,
          scope_key: key,
          operation: @operation,
          idempotency_key: @idempotency_key,
          request_digest: @request_digest,
          response_status: product.status,
          response_body: product.body
        )
        @pending_receipt.save!
      end
  end
end
