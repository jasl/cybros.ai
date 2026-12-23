module Rho
  module TelegramText
    LIMIT = 4096

    def self.units(text)
      text.encode(Encoding::UTF_16LE).bytesize / 2
    end
  end
end
