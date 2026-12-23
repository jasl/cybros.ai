class CascadeConversationOutbox < ActiveRecord::Migration[8.2]
  def change
    remove_foreign_key :outbox_messages, :conversations, on_delete: :nullify
    add_foreign_key :outbox_messages, :conversations, on_delete: :cascade
  end
end
