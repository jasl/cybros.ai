module WorkspaceStoreHelper
  def workspace_store_inventory(default_namespace: nil)
    inventory_filters(:namespace).presence || { "namespace" => default_namespace }.compact
  end
end
