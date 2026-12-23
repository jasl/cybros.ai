module Sweeps
  class RecoveryJob < ApplicationJob
    def perform
      Maintenance.recover
    end
  end
end
