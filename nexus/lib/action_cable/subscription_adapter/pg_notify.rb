require "base64"
require "json"
require "openssl"
require "pg"
require "securerandom"

module ActionCable
  module SubscriptionAdapter
    # Zero-table, zero-WAL PostgreSQL LISTEN/NOTIFY Action Cable bus.
    # Small payloads (<= 6,500 bytes) ride a single NOTIFY frame; larger
    # snapshots transparently split into Base64 chunks on the same connection
    # and reassemble in FIFO order on the listener thread.
    class PgNotify < Base
      prepend ChannelPrefix

      BUS_CHANNEL = "nexus_cable".freeze
      INLINE_BYTE_LIMIT = 6_500
      CHUNK_SLICE_BYTES = 4_800
      CHUNK_TTL_SECONDS = 15.0

      def initialize(*)
        super
        @listener_mutex = Mutex.new
        @broadcast_mutex = Mutex.new
        @listener = nil
        @broadcast_ar_conn = nil
      end

      def broadcast(channel, payload)
        envelope = JSON.generate("c" => channel_identifier(channel), "p" => payload.to_s)
        @broadcast_mutex.synchronize do
          with_publisher_connection do |pg_conn|
            if envelope.bytesize <= INLINE_BYTE_LIMIT
              notify_raw(pg_conn, envelope)
            else
              encoded = Base64.strict_encode64(envelope)
              slices = encoded.scan(/.{1,#{CHUNK_SLICE_BYTES}}/m)
              msg_id = SecureRandom.hex(8)
              total = slices.length
              slices.each_with_index do |slice, index|
                chunk = JSON.generate("k" => msg_id, "i" => index, "n" => total, "d" => slice)
                notify_raw(pg_conn, chunk)
              end
            end
          end
        end
      end

      def subscribe(channel, callback, success_callback = nil)
        listener.add_subscriber(channel_identifier(channel), callback, success_callback)
      end

      def unsubscribe(channel, callback)
        listener.remove_subscriber(channel_identifier(channel), callback)
      end

      def shutdown
        @listener_mutex.synchronize do
          @listener&.shutdown
          @listener = nil
        end
        @broadcast_mutex.synchronize do
          disconnect_publisher
        end
      end

      def open_dedicated_connection
        ar_conn = ActiveRecord::Base.connection_pool.new_connection
        pg_conn = ar_conn.raw_connection
        pg_conn.exec("SET application_name = #{pg_conn.escape_identifier(identifier)}")
        [ar_conn, pg_conn]
      end

      private

        def channel_identifier(channel)
          channel.bytesize > 63 ? OpenSSL::Digest::SHA1.hexdigest(channel) : channel
        end

        def listener
          @listener || @listener_mutex.synchronize { @listener ||= Listener.new(self, executor) }
        end

        def notify_raw(pg_conn, text)
          pg_conn.exec_params("SELECT pg_notify($1, $2)", [BUS_CHANNEL, text])
        end

        def with_publisher_connection
          retries = 0
          begin
            @broadcast_ar_conn, @broadcast_pg_conn = open_dedicated_connection if @broadcast_pg_conn.nil? || @broadcast_pg_conn.finished?
            yield @broadcast_pg_conn
          rescue PG::Error, IOError, SystemCallError
            disconnect_publisher
            retries += 1
            retry if retries <= 1
            raise
          end
        end

        def disconnect_publisher
          @broadcast_ar_conn&.disconnect!
        rescue StandardError
          nil
        ensure
          @broadcast_ar_conn = nil
          @broadcast_pg_conn = nil
        end

        class Listener < SubscriberMap::Async
          ChunkBuffer = Struct.new(:total, :parts, :started_at, keyword_init: true)

          def initialize(adapter, executor)
            super(executor)
            @adapter = adapter
            @stopping = false
            @ready = Queue.new
            @chunks = {}

            @thread = Thread.new { listen_loop }
            @ready.pop
          end

          def shutdown
            @stopping = true
            @thread.join(2)
          end

          private

            def listen_loop
              signaled = false
              until @stopping
                ar_conn = nil
                begin
                  ar_conn, pg_conn = @adapter.open_dedicated_connection
                  pg_conn.exec("LISTEN #{pg_conn.escape_identifier(BUS_CHANNEL)}")
                  unless signaled
                    @ready << true
                    signaled = true
                  end

                  until @stopping
                    pg_conn.wait_for_notify(0.5) do |_chan, _pid, raw|
                      consume_frame(raw)
                    end
                    evict_stale_chunks
                  end
                rescue PG::Error, IOError, SystemCallError
                  unless signaled
                    @ready << true
                    signaled = true
                  end
                  sleep(0.5) unless @stopping
                ensure
                  begin
                    ar_conn&.disconnect!
                  rescue StandardError
                    nil
                  end
                end
              end
            ensure
              @ready << true unless signaled
            end

            def consume_frame(raw)
              parsed = JSON.parse(raw)
              if parsed.key?("c")
                broadcast(parsed.fetch("c"), parsed.fetch("p"))
              elsif parsed.key?("k")
                assemble_chunk(parsed)
              end
            rescue JSON::ParserError, KeyError
              nil
            end

            def assemble_chunk(parsed)
              key = parsed.fetch("k")
              total = Integer(parsed.fetch("n"))
              index = Integer(parsed.fetch("i"))
              now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
              entry = (@chunks[key] ||= ChunkBuffer.new(total: total, parts: {}, started_at: now))
              entry.parts[index] = parsed.fetch("d")
              return unless entry.parts.size == entry.total

              @chunks.delete(key)
              assembled = Base64.strict_decode64((0...entry.total).map { |idx| entry.parts.fetch(idx) }.join)
              envelope = JSON.parse(assembled)
              broadcast(envelope.fetch("c"), envelope.fetch("p"))
            end

            def evict_stale_chunks
              return if @chunks.empty?

              cutoff = Process.clock_gettime(Process::CLOCK_MONOTONIC) - CHUNK_TTL_SECONDS
              @chunks.delete_if { |_k, entry| entry.started_at < cutoff }
            end
        end
    end
  end
end
