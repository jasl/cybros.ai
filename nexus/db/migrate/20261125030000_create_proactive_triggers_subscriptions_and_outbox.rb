class CreateProactiveTriggersSubscriptionsAndOutbox < ActiveRecord::Migration[8.2]
  def up
    remove_index :model_invocations, name: :index_model_invocations_on_queued_scan
    add_index :model_invocations, [:priority, :created_at, :id],
      order: { priority: :desc },
      where: "((status)::text = 'queued'::text)",
      name: "index_model_invocations_on_queued_scan"

    create_table :external_triggers do |t|
      t.bigint :account_id, null: false
      t.bigint :workspace_id, null: false
      t.uuid :public_id, default: -> { connection.database_version >= 180_000 ? "uuidv7()" : "uuid_generate_v7()" }, null: false
      t.string :source_key, limit: 64, null: false
      t.string :external_id, limit: 160, null: false
      t.string :thread_key, limit: 192, null: false
      t.string :actor_id, limit: 128
      t.string :actor_kind, default: "human", null: false
      t.boolean :addressed, default: false, null: false
      t.jsonb :payload, default: {}, null: false
      t.jsonb :entries, default: [], null: false
      t.jsonb :disposition, default: {}, null: false
      t.timestamps null: false

      t.index [:account_id], name: "index_external_triggers_on_account_id"
      t.index [:public_id], name: "index_external_triggers_on_public_id", unique: true
      t.index [:workspace_id, :source_key, :external_id], name: "index_external_triggers_on_dedup", unique: true
      t.index [:workspace_id, :source_key, :thread_key, :id], name: "index_external_triggers_on_thread"
    end

    create_table :thread_subscriptions do |t|
      t.bigint :account_id, null: false
      t.bigint :workspace_id, null: false
      t.bigint :conversation_id, null: false
      t.uuid :public_id, default: -> { connection.database_version >= 180_000 ? "uuidv7()" : "uuid_generate_v7()" }, null: false
      t.string :source_key, limit: 64, null: false
      t.string :thread_key, limit: 192, null: false
      t.string :mode, default: "active", null: false
      t.datetime :stopped_at
      t.timestamps null: false

      t.index [:account_id], name: "index_thread_subscriptions_on_account_id"
      t.index [:conversation_id, :source_key, :thread_key], name: "index_thread_subscriptions_on_identity", unique: true
      t.index [:public_id], name: "index_thread_subscriptions_on_public_id", unique: true
      t.index [:workspace_id, :source_key, :thread_key], name: "index_thread_subscriptions_on_thread"
    end

    create_table :outbox_messages do |t|
      t.bigint :account_id, null: false
      t.bigint :workspace_id, null: false
      t.bigint :conversation_id
      t.bigint :creating_user_id, null: false
      t.uuid :public_id, default: -> { connection.database_version >= 180_000 ? "uuidv7()" : "uuid_generate_v7()" }, null: false
      t.string :channel_key, limit: 64, null: false
      t.string :thread_key, limit: 192, null: false
      t.string :purpose, default: "message", null: false
      t.string :idempotency_key, limit: 160, null: false
      t.string :status, default: "pending", null: false
      t.text :body, null: false
      t.jsonb :metadata, default: {}, null: false
      t.integer :attempts_count, default: 0, null: false
      t.string :last_error, limit: 255
      t.string :dropped_reason
      t.datetime :next_attempt_at, null: false
      t.datetime :sent_at
      t.datetime :dropped_at
      t.timestamps null: false

      t.index [:account_id], name: "index_outbox_messages_on_account_id"
      t.index [:conversation_id, :channel_key, :thread_key, :id], name: "index_outbox_messages_on_lane"
      t.index [:creating_user_id], name: "index_outbox_messages_on_creating_user_id"
      t.index [:public_id], name: "index_outbox_messages_on_public_id", unique: true
      t.index [:workspace_id, :idempotency_key], name: "index_outbox_messages_on_idempotency", unique: true
      t.index [:workspace_id, :status, :next_attempt_at, :id], name: "index_outbox_messages_on_due"
    end

    add_foreign_key :external_triggers, :accounts
    add_foreign_key :external_triggers, :workspaces, on_delete: :cascade
    add_foreign_key :thread_subscriptions, :accounts
    add_foreign_key :thread_subscriptions, :conversations, on_delete: :cascade
    add_foreign_key :thread_subscriptions, :workspaces, on_delete: :cascade
    add_foreign_key :outbox_messages, :accounts
    add_foreign_key :outbox_messages, :conversations, on_delete: :nullify
    add_foreign_key :outbox_messages, :users, column: :creating_user_id
    add_foreign_key :outbox_messages, :workspaces, on_delete: :cascade
  end

  def down
    drop_table :outbox_messages
    drop_table :thread_subscriptions
    drop_table :external_triggers

    remove_index :model_invocations, name: :index_model_invocations_on_queued_scan
    add_index :model_invocations, [:created_at, :id],
      where: "((status)::text = 'queued'::text)",
      name: "index_model_invocations_on_queued_scan"
  end
end
