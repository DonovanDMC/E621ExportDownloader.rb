# frozen_string_literal: true
# typed: strict

require("active_support/notifications")
require("faraday")
require("json")

module E621ExportDownloader
  class Client
    extend(T::Sig)

    Logger = ::Logger.new($stdout)

    # transient network failures (DNS resolution, connection resets, timeouts, ...) worth retrying
    RETRYABLE_ERRORS = T.let([Faraday::ConnectionFailed, Faraday::TimeoutError, Faraday::SSLError].freeze, T::Array[T.class_of(Faraday::Error)])

    sig { returns(Options) }
    attr_reader(:options)

    sig { params(options: T.nilable(Options)).void }
    def initialize(options = nil)
      @options = T.let(options || Options.new, Options)
      @export_cache = T.let(nil, T.nilable(T::Array[APIExportData]))
    end

    sig { params(block: T.proc.params(arg0: Options::Builder).void).void }
    def config(&block)
      builder = Options::Builder.new(@options)
      block.call(builder)
      @options = Options.new(
        cache:             builder.cache,
        validate_checksum: builder.validate_checksum,
        parsers:           builder.parsers,
        retries:           builder.retries,
        retry_delay:       builder.retry_delay,
      )
    end

    sig { returns(Faraday::Connection) }
    def connection
      Faraday.new(headers: { "User-Agent" => Constants::USER_AGENT })
    end

    sig { params(msg: String, header: T::Array[String]).void }
    def debug(msg, header: [])
      Logger.debug("[e621_export_downloader#{":#{header.join(':')}" unless header.empty?}] #{msg}")
    end

    # Fires "retry.e621_export_downloader" (payload: {header:, attempt:, error:,
    # message:, delay:}) once per retried attempt — nothing else in the gem
    # otherwise surfaces transient network failures beyond a debug log line,
    # so a caller wanting to alert/count on flaky-connection retries has
    # somewhere to hook in. Not fired on the final, re-raised failure — by
    # that point it's an ordinary exception the caller already sees directly.
    sig { params(header: T::Array[String], block: T.proc.returns(T.untyped)).returns(T.untyped) }
    def with_retries(header: [], &block)
      attempts = 0
      begin
        attempts += 1
        block.call
      rescue *RETRYABLE_ERRORS => e
        raise if attempts > options.retries
        delay = options.retry_delay * attempts
        debug("attempt #{attempts} failed (#{e.class}: #{e.message}), retrying in #{delay}s", header: header)
        ActiveSupport::Notifications.instrument("retry.e621_export_downloader", header: header, attempt: attempts, error: e.class.name, message: e.message, delay: delay)
        sleep(delay)
        retry
      end
    end

    sig { params(type: T.any(Types, String)).returns(Export[T.untyped]) }
    def get(type)
      type = string_to_type(type) if type.is_a?(String)
      T.assert_type!(type, Types)
      data = get_data.find { |d| d.name == type }
      raise(ResolveError, "Export data for \"#{type.serialize}\" not found") if data.nil?
      debug("creating export for #{type.serialize}")
      Export.new(data: data, client: self, type: type, parser: options.parsers.public_send(type.serialize))
    end

    sig { params(type: T.any(Types, String)).returns(ExportHelper[T.untyped]) }
    def get_deferred(type)
      type = string_to_type(type) if type.is_a?(String)
      T.assert_type!(type, Types)
      debug("creating deferred export for #{type.serialize}")
      ExportHelper.new(type: type, client: self)
    end

    sig { returns(T::Array[APIExportData]) }
    def get_data
      return @export_cache unless @export_cache.nil?
      debug("fetching export data from api")
      res = with_retries(header: ["export_data"]) { connection.get(Constants::API_URL) }
      raise(ResolveError, "Failed to fetch exports: #{res.status} #{res.reason_phrase}") unless res.success?
      data = JSON.parse(T.unsafe(res).body)
      result = T.let(data.map do |d|
        APIExportData.new(
          name:       Types.deserialize(d["name"]),
          file_name:  d["file_name"],
          file_size:  d["file_size"].to_i,
          checksum:   d["checksum"],
          updated_at: d["updated_at"],
          url:        d["url"],
        )
      end, T::Array[APIExportData])
      @export_cache = result
    end

    private

    sig { params(type: String).returns(Types) }
    def string_to_type(type)
      case type
      when "artists"              then Types::Artists
      when "bulk_update_requests" then Types::BulkUpdateRequests
      when "pools"                then Types::Pools
      when "posts"                then Types::Posts
      when "post_replacements"    then Types::PostReplacements
      when "post_versions"        then Types::PostVersions
      when "tag_aliases"          then Types::TagAliases
      when "tag_implications"     then Types::TagImplications
      when "tags"                 then Types::Tags
      when "wiki_pages"           then Types::WikiPages
      else raise(ArgumentError, "invalid type: #{type}")
      end
    end
  end
end
