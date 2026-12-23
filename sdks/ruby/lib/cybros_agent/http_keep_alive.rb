require "httpx"
require "socket"

module CybrosAgent
  # Evicts idle pooled sockets that the server or NAT gateway already closed
  # before a new request writes a single byte, giving persistent keep-alive
  # reuse without enabling HTTPX's hidden mid-flight request retries.
  module HttpKeepAlive
    module PoolMethods
      private

        def acquire_connection(uri, options)
          loop do
            connection = super
            return nil unless connection

            if stale_idle_connection?(connection)
              evict_stale_connection(connection)
              next
            end

            return connection
          end
        end

        def evict_stale_connection(connection)
          begin
            connection.force_reset
          rescue StandardError
            nil
          end
          @connections_counter -= 1
          @origin_conds.delete(connection.origin) if (@origin_counters[connection.origin.to_s] -= 1).zero?
        end

        def stale_idle_connection?(connection)
          return true if connection.state == :closed

          io = connection.to_io
          socket = io.to_io
          return false unless socket.wait_readable(0)

          # An idle HTTP/1.1 keep-alive connection has zero server-initiated
          # frames: any readable byte before sending a request is EOF, RST, or
          # a TLS close_notify alert. On HTTP/2, control frames are valid while
          # an empty peek indicates TCP EOF.
          return true if connection.instance_variable_get(:@http2_Connection).nil? &&
            connection.instance_variable_get(:@parser).class.name.to_s.end_with?("HTTP1")

          peeked = socket.recv_nonblock(1, Socket::MSG_PEEK, exception: false)
          peeked.nil? || peeked == ""
        rescue IOError, SystemCallError, NoMethodError
          true
        end
    end
  end
end
