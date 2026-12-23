module Nexus
  # Optional deployment-wide STUN/TURN configuration (`NEXUS_ICE_SERVERS`),
  # projected onto task realtime handshakes so intranet Runners and browsers
  # share one relay source of truth without duplicating per-node settings.
  module IceServers
    ALLOWED_KEYS = %w[urls username credential].freeze

    module_function

    def configured(raw = ENV["NEXUS_ICE_SERVERS"])
      text = raw.to_s.strip
      return [] if text.empty?

      parsed = Array.try_convert(JSON.parse(text)) || []
      parsed.filter_map { |item| normalize_entry(item) }
    rescue JSON::ParserError
      []
    end

    def normalize_entry(item)
      hash = Hash.try_convert(item)
      return nil if hash.nil?
      return nil unless (hash.keys - ALLOWED_KEYS).empty?

      urls = normalize_urls(hash["urls"])
      return nil if urls.empty?

      entry = { "urls" => urls }
      username = String.try_convert(hash["username"])
      credential = String.try_convert(hash["credential"])
      entry["username"] = username if username.present?
      entry["credential"] = credential if credential.present?
      entry
    end
    private_class_method :normalize_entry

    def normalize_urls(raw_urls)
      single = String.try_convert(raw_urls)
      list = single ? [single] : (Array.try_convert(raw_urls) || [])
      list.filter_map do |url|
        text = String.try_convert(url)&.strip
        text if text.present?
      end
    end
    private_class_method :normalize_urls
  end
end
