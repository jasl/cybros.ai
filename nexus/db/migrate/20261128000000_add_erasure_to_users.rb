class AddErasureToUsers < ActiveRecord::Migration[8.2]
  def up
    add_column :users, :erased_at, :datetime

    remove_index :users, name: "index_users_on_account_agent_identifier"
    add_index :users, [:account_id, :agent_identifier],
      name: "index_users_on_account_agent_identifier",
      unique: true,
      where: "agent_identifier IS NOT NULL AND erased_at IS NULL"
  end

  def down
    remove_index :users, name: "index_users_on_account_agent_identifier"
    add_index :users, [:account_id, :agent_identifier],
      name: "index_users_on_account_agent_identifier",
      unique: true,
      where: "agent_identifier IS NOT NULL"

    remove_column :users, :erased_at
  end
end
