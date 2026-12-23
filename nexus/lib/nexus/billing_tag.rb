module Nexus
  module BillingTag
    MAX_LENGTH = 128

    module_function

    def normalize(value)
      value.to_s.strip.presence
    end

    def valid?(key)
      key.nil? || key.length <= MAX_LENGTH
    end
  end
end
