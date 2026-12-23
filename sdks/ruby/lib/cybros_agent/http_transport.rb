require "httpx"
require "json"
require "uri"
require_relative "http_deadline"
require_relative "http_keep_alive"

module CybrosAgent
  # The one httpx transport behind the API clients and the device flow. The
  # bearer is a header set per request, not httpx's :auth plugin, which
  # memoises the token and would keep presenting a rotated-out one.
  class HttpTransport
    DEFAULT_OPERATION_TIMEOUT = 30
    DEFAULT_KEEP_ALIVE_TIMEOUT = 20
    MAX_IDLE_SESSIONS = 4
    TOTAL_TIMEOUT_MULTIPLIER = 4
    METHODS = %i[get post patch put delete].freeze
    REQUEST_NOT_SENT_ERRORS = [
      HTTPX::ConnectTimeoutError,
      HTTPX::ConnectionError,
      HTTPX::PoolTimeoutError,
      HTTPX::ResolveError,
      HTTPX::ResolveTimeoutError,
      HTTPX::SettingsTimeoutError,
      HTTPX::TLSError,
      HTTPX::TotalRequestTimeoutError,
    ].freeze
    # The failures httpx raises RAW, outside its ErrorResponse path: a
    # refused connect on the FIRST resolved address (`::1` for a `localhost`
    # URL against a 127.0.0.1-bound kernel — an ordinary dev setup) comes up
    # from the selector as the bare Errno, and a socket torn down under a
    # streamed body the same way. Each is a transport failure to the caller,
    # whose whole retry policy reads TransportError (rho's until and
    # maintenance loops rescue nothing else); none says whether bytes were
    # sent, so none is RequestNotSentError.
    RAW_TRANSPORT_ERRORS = [SystemCallError, SocketError, IOError].freeze

    def initialize(base_url:, timeout: DEFAULT_OPERATION_TIMEOUT, keep_alive_timeout: DEFAULT_KEEP_ALIVE_TIMEOUT)
      @base = URI(base_url.to_s.chomp("/"))
      @operation_timeout = positive_timeout(timeout)
      @keep_alive_timeout = positive_timeout(keep_alive_timeout)
      @resolver_cache = HTTPX::Options.new.resolver_cache
      @pool_mutex = Mutex.new
      @session = build_session(timeout)
      @session_in_use = false
      @idle_sessions = []
      @closed = false
    end

    def close
      sessions = @pool_mutex.synchronize do
        @closed = true
        taken = @idle_sessions.dup
        @idle_sessions.clear
        taken << @session unless @session_in_use
        taken
      end
      sessions.each(&:close)
      nil
    end

    # Resolve, connect and TLS all run before httpx's total-request timer
    # starts, so each phase is capped by the call's own budget. A `form:`
    # holding a file streams as multipart with httpx owning the boundary.
    # A `sink:` (an IO) streams the RESPONSE body into it chunk by chunk
    # through httpx's stream plugin — the bytes read never
    # holds a 100 MB capture in memory — and the Response then carries no
    # body; a refusal's JSON envelope still comes back as a body, since an
    # error is read whole. Passed only by a caller that streams, the
    # `form:` rule: a transport written before it answers no such keyword.
    def call(path, method: :get, credential: nil, body: nil, form: nil, params: nil, headers: {},
             timeout:, accept: JSON_MEDIA, sink: nil)
      timeout = positive_timeout(timeout)
      raise ArgumentError, "unsupported method #{method.inspect}" unless METHODS.include?(method)

      request = {
        headers: request_headers(credential:, body:, headers:, accept:),
        timeout: phase_timeouts(timeout),
        resolver_options: { timeouts: bounded_resolve_timeouts(timeout) },
        **{ json: body, form:, params: }.compact,
      }
      return streamed(method, path, request, sink) if sink

      response = with_session { |session| session.request(method, path, **request) }
      raise transport_error(response) if response.is_a?(HTTPX::ErrorResponse)

      Response.new(status: response.status, headers: response.headers, body: read(response, accept:))
    rescue *RAW_TRANSPORT_ERRORS => error
      forget_resolution(path)
      raise TransportError, "#{error.class}: #{error.message}"
    rescue TransportError
      forget_resolution(path)
      raise
    end

    private

      # A service replacement may change its address before the DNS TTL
      # expires. HTTPX retains that address after a failed connection. Evict
      # its cached entries so the caller's next request resolves again; the
      # failed request is never replayed here, even when it was not sent.
      def forget_resolution(path)
        hostname = @base.merge(path).host
        @resolver_cache.get(hostname)&.each do |address|
          @resolver_cache.evict(hostname, address)
        end
      end

      # Start the request through #each. Reading status first can consume an
      # empty response, after which #each can dispatch the request again.
      def streamed(method, path, request, sink)
        with_session do |base_session|
          stream = base_session.plugin(:stream).request(method, path, **request, stream: true)
          envelope = "".b

          begin
            stream.each do |chunk|
              if (200..299).cover?(stream.status)
                sink.write(chunk)
              else
                envelope << chunk
              end
            end
          rescue HTTPX::HTTPError => error
            # HTTPX raises for 4xx/5xx after yielding the response body.
            raise unless error.response.equal?(stream.request.response)
          rescue HTTPX::Error
            # The stream enumerator raises the failure stored on its request.
            # Reuse its dispatch state, without retaining an unscrubbed cause.
            raise transport_error(stream.request.response), cause: nil
          end

          response = stream.request.response
          Response.new(status: response.status, headers: response.headers, body: parse(envelope, accept: JSON_MEDIA))
        end
      end

      def build_session(timeout = @operation_timeout)
        HTTPX.plugin(HttpKeepAlive).plugin(HttpDeadline).with(
          origin: @base,
          base_path: @base.path,
          persistent: true,
          max_connections_per_origin: 1,
          resolver_cache: @resolver_cache,
          debug_redact: true,
          timeout: {
            keep_alive_timeout: @keep_alive_timeout,
            operation_timeout: timeout,
            total_request_timeout: timeout * TOTAL_TIMEOUT_MULTIPLIER,
          }
        )
      end

      def with_session
        session, primary = checkout_session
        yield session
      ensure
        checkin_session(session, primary) if session
      end

      def checkout_session
        @pool_mutex.synchronize do
          if !@session_in_use
            @session_in_use = true
            return [@session, true]
          end
          pooled = @idle_sessions.pop
          return [pooled, false] if pooled
        end
        [build_session, false]
      end

      def checkin_session(session, primary)
        to_close = nil
        @pool_mutex.synchronize do
          if primary
            @session_in_use = false
            to_close = session if @closed
          elsif @closed || @idle_sessions.length >= MAX_IDLE_SESSIONS - 1
            to_close = session
          else
            @idle_sessions << session
          end
        end
        to_close&.close
      end

      # The credential's Authorization is merged last: a caller can add
      # Idempotency-Key, but never speak as a different principal.
      def request_headers(credential:, body:, headers:, accept:)
        base = { "Accept" => accept }
        base["Content-Type"] = JSON_MEDIA unless body.nil?
        base = base.merge(headers)
        credential.nil? ? base : base.merge("Authorization" => "Bearer #{credential}")
      end

      def phase_timeouts(timeout)
        {
          connect_timeout: [HTTPX::Options::CONNECT_TIMEOUT, timeout].min,
          settings_timeout: [HTTPX::Options::SETTINGS_TIMEOUT, timeout].min,
          keep_alive_timeout: @keep_alive_timeout,
          operation_timeout: [@operation_timeout, timeout].min,
          total_request_timeout: timeout,
        }
      end

      def bounded_resolve_timeouts(timeout)
        remaining = timeout
        HTTPX::Resolver::RESOLVE_TIMEOUT.filter_map do |default_timeout|
          if remaining.positive?
            bounded_timeout = [default_timeout, remaining].min
            remaining -= bounded_timeout
            bounded_timeout
          end
        end
      end

      def positive_timeout(timeout)
        unless timeout.is_a?(Numeric) && timeout.finite? && timeout.positive?
          raise ArgumentError, "timeout must be finite and positive"
        end

        timeout
      end

      def transport_error(response)
        error = response.error
        unsent = !response.request.started? && REQUEST_NOT_SENT_ERRORS.any? { |kind| error.is_a?(kind) }
        (unsent ? RequestNotSentError : TransportError).new(error.message)
      end

      # A non-JSON or empty body is not a transport failure: the status ladder
      # classifies it and the client raises MalformedResponse when a success
      # needed a payload it did not get.
      def read(response, accept:) = parse(response.body.to_s, accept: accept)

      def parse(body, accept:)
        return nil if body.empty?
        return body.b unless accept == JSON_MEDIA

        JSON.parse(body)
      rescue JSON::ParserError
        nil
      end
  end
end
