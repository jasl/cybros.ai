class SimplifyContentEventsAndReceipts < ActiveRecord::Migration[8.2]
  def up
    add_column :content_bodies, :entries, :jsonb, default: [], null: false

    drop_table :content_body_entries
    drop_table :content_fragments

    drop_table :inference_request_event_items
    drop_table :inference_request_events
    drop_table :inference_request_event_cursors

    drop_table :workspace_command_receipts
    drop_table :conversation_command_receipts
    drop_table :run_create_receipts
    drop_table :run_append_receipts
    drop_table :inference_request_create_receipts

    create_table :idempotency_receipts do |t|
      t.bigint :account_id, null: false
      t.bigint :workspace_id
      t.bigint :acting_user_id
      t.string :host_type, limit: 32
      t.bigint :host_id
      t.string :scope_key, limit: 160, null: false
      t.string :operation, limit: 32, null: false
      t.string :idempotency_key, limit: 255, null: false
      t.string :request_digest, limit: 64, null: false
      t.integer :response_status, default: 200, null: false
      t.jsonb :response_body, default: {}, null: false
      t.timestamps null: false

      t.index [:account_id], name: "index_idempotency_receipts_on_account_id"
      t.index [:acting_user_id], name: "index_idempotency_receipts_on_acting_user_id"
      t.index [:created_at, :id], name: "index_idempotency_receipts_on_created_at_and_id"
      t.index [:host_type, :host_id, :id], name: "index_idempotency_receipts_on_host_and_id"
      t.index [:scope_key, :idempotency_key], name: "index_idempotency_receipts_on_scope_and_key", unique: true
      t.index [:workspace_id, :id], name: "index_idempotency_receipts_on_workspace_id_and_id"
    end

    add_foreign_key :idempotency_receipts, :accounts
    add_foreign_key :idempotency_receipts, :users, column: :acting_user_id
    add_foreign_key :idempotency_receipts, :workspaces, on_delete: :cascade
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
