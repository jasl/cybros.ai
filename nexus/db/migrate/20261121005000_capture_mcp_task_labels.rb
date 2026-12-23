class CaptureMcpTaskLabels < ActiveRecord::Migration[8.2]
  def change
    change_table :tasks, bulk: true do |t|
      t.string :mcp_display_name, limit: 100
      t.string :mcp_account_label, limit: 256
    end
  end
end
