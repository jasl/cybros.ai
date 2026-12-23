module Sweeps
  class HygieneJob < ApplicationJob
    def perform
      Maintenance.reap_hygiene
    end
  end
end
