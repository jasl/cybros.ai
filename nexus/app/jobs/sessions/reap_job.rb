class Sessions::ReapJob < ApplicationJob
  def perform(fenced_after_id)
    Sweeps::Maintenance.reap_sessions(fenced_after_id)
  end
end
