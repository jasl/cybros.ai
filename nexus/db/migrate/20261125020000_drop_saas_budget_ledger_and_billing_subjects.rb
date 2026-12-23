class DropSaasBudgetLedgerAndBillingSubjects < ActiveRecord::Migration[8.2]
  def up
    drop_table :usage_budget_entries
    drop_table :usage_budgets
    drop_table :billing_subjects

    remove_column :conversations, :billing_subject_public_id
    remove_column :runs, :billing_subject_public_id
    remove_column :inference_requests, :billing_subject_public_id
    remove_column :usage_records, :billing_subject_public_id

    remove_index :usage_records, name: :index_usage_records_on_unsettled
    remove_column :usage_records, :spend_settled_at

    remove_index :model_invocation_attempts, name: :index_attempts_settlement_frontier
    remove_column :model_invocation_attempts, :settlement_state

    add_column :users, :cost_limit, :decimal, precision: 38, scale: 18
    add_index :usage_records, [:account_id, :payer_user_public_id], name: "index_usage_records_on_payer"
    add_index :usage_records, [:account_id, :consumer_user_public_id], name: "index_usage_records_on_consumer"
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
