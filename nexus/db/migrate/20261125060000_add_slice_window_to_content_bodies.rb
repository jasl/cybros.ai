class AddSliceWindowToContentBodies < ActiveRecord::Migration[8.2]
  def up
    add_column :content_bodies, :prefix_offset, :integer, default: 0, null: false
    add_column :content_bodies, :prefix_length, :integer, default: 0, null: false
    add_column :content_bodies, :head_entries, :jsonb, default: [], null: false
  end

  def down
    remove_column :content_bodies, :head_entries
    remove_column :content_bodies, :prefix_length
    remove_column :content_bodies, :prefix_offset
  end
end
