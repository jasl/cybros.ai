module Rho
  class Daemon
    # The one owner of the transport, read at call time so a test swapping it
    # after boot is observed by every collaborator. Production reuses one
    # persistent HTTP transport across planes instead of opening a fresh TLS
    # session per request.
    class Wire
      attr_reader :api_transport

      def initialize(base_url:, api_transport: nil)
        @base_url = base_url
        self.api_transport = api_transport
      end

      # Select the owned transport before publishing the override to readers.
      # Clients on both planes can then share it without a first-request race.
      def api_transport=(override)
        @owned_transport ||= CybrosAgent::HttpTransport.new(base_url: @base_url) unless override
        @api_transport = override
      end

      def transport = @api_transport || @owned_transport

      def client(credential = nil, credential_provider: nil)
        CybrosAgent::Client.new(base_url: @base_url, credential: credential,
          credential_provider: credential_provider, transport: transport)
      end

      # The executor plane, on the transport credential: announcements,
      # inbox polling and task lifecycle operations.
      def executor_client(credential = nil, credential_provider: nil)
        CybrosAgent::ExecutorClient.new(base_url: @base_url, credential: credential,
          credential_provider: credential_provider, transport: transport)
      end

      def close = @owned_transport&.close
    end
  end
end
