class AddCostLimitPeriodAndUsageWindowIndexes < ActiveRecord::Migration[8.2]
  def up
    add_column :users, :cost_limit_period, :string, default: "monthly", null: false

    remove_index :usage_records, name: "index_usage_records_on_payer"
    remove_index :usage_records, name: "index_usage_records_on_consumer"
    add_index :usage_records, [:account_id, :payer_user_public_id, :recorded_at],
      name: "index_usage_records_on_payer"
    add_index :usage_records, [:account_id, :consumer_user_public_id, :recorded_at],
      name: "index_usage_records_on_consumer"
  end

  def down
    remove_index :usage_records, name: "index_usage_records_on_payer"
    remove_index :usage_records, name: "index_usage_records_on_consumer"
    add_index :usage_records, [:account_id, :payer_user_public_id], name: "index_usage_records_on_payer"
    add_index :usage_records, [:account_id, :consumer_user_public_id], name: "index_usage_records_on_consumer"

    remove_column :users, :cost_limit_period
  end
end
