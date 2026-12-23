class AddPrefixChainToContentBodies < ActiveRecord::Migration[8.2]
  def up
    add_column :content_bodies, :prefix_body_id, :bigint
    add_column :content_bodies, :chain_depth, :integer, default: 0, null: false

    add_index :content_bodies, :prefix_body_id,
      where: "(prefix_body_id IS NOT NULL)",
      name: "index_content_bodies_on_prefix_body_id"
    add_foreign_key :content_bodies, :content_bodies, column: :prefix_body_id
  end

  def down
    remove_foreign_key :content_bodies, column: :prefix_body_id
    remove_index :content_bodies, name: "index_content_bodies_on_prefix_body_id"
    remove_column :content_bodies, :chain_depth
    remove_column :content_bodies, :prefix_body_id
  end
end
