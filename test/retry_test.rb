# frozen_string_literal: true

require("minitest/autorun")
require("active_support/notifications")
require("digest")
require("fileutils")
require("zlib")
require("e621_export_downloader")

# A connection double whose #get fails with a transient Faraday error a configurable
# number of times before succeeding, to exercise the download retry/reset behavior.
# #head always succeeds so failures are isolated to the streaming GET path.
class FlakyConnection
  def initialize(fail_times:, chunks: [])
    @fail_times = fail_times
    @get_attempts = 0
    @chunks = chunks
  end

  def head(_url)
    Struct.new(:success?).new(true)
  end

  def get(_url)
    @get_attempts += 1
    raise(Faraday::ConnectionFailed, "transient dns failure") if @get_attempts <= @fail_times

    req = Struct.new(:options).new(Struct.new(:on_data).new)
    yield(req)

    received = 0
    @chunks.each do |chunk|
      received += chunk.bytesize
      req.options.on_data.call(chunk, received)
    end

    Struct.new(:status, :reason_phrase, :success?).new(200, "OK", true)
  end
end

class WithRetriesTest < Minitest::Test
  def build_client(retries: 2)
    E621ExportDownloader::Client.new(
      E621ExportDownloader::Client::Options.new(retries: retries, retry_delay: 0),
    )
  end

  def test_with_retries_recovers_after_transient_failures_within_the_retry_budget
    client = build_client(retries: 2)
    attempts = 0
    result = client.with_retries do
      attempts += 1
      raise(Faraday::ConnectionFailed, "boom") if attempts < 3
      :ok
    end
    assert_equal(:ok, result)
    assert_equal(3, attempts)
  end

  def test_with_retries_raises_once_the_retry_budget_is_exhausted
    client = build_client(retries: 1)
    attempts = 0
    assert_raises(Faraday::ConnectionFailed) do
      client.with_retries do
        attempts += 1
        raise(Faraday::ConnectionFailed, "boom")
      end
    end
    assert_equal(2, attempts)
  end

  def test_with_retries_does_not_retry_non_transient_errors
    client = build_client(retries: 5)
    attempts = 0
    assert_raises(ArgumentError) do
      client.with_retries do
        attempts += 1
        raise(ArgumentError, "not a network error")
      end
    end
    assert_equal(1, attempts)
  end

  def test_with_retries_instruments_a_retry_notification_per_retried_attempt_only
    client = build_client(retries: 2)
    events = []
    callback = ->(_name, _start, _finish, _id, payload) { events << payload }

    attempts = 0
    ActiveSupport::Notifications.subscribed(callback, "retry.e621_export_downloader") do
      client.with_retries(header: ["test"]) do
        attempts += 1
        raise(Faraday::ConnectionFailed, "boom") if attempts < 3
        :ok
      end
    end

    assert_equal(2, events.size)
    assert_equal([1, 2], events.map { |e| e[:attempt] })
    assert_equal(["test"], events.first[:header])
    assert_equal("Faraday::ConnectionFailed", events.first[:error])
  end
end

class ExportRetryTest < Minitest::Test
  def setup
    @csv_content = "id,name\n1,foo\n"
    @compressed = Zlib.gzip(@csv_content)
  end

  def teardown
    FileUtils.rm_rf(E621ExportDownloader::Constants::TEMP_DIR)
  end

  def build_export(connection, retries: 2)
    data = E621ExportDownloader::APIExportData.new(
      name:       E621ExportDownloader::Types::Posts,
      file_name:  "posts-retry-test.csv",
      file_size:  @compressed.bytesize,
      checksum:   Digest::SHA256.hexdigest(@compressed),
      updated_at: "2026-01-01",
      url:        "https://example.com/posts.csv.gz",
    )
    client = E621ExportDownloader::Client.new(
      E621ExportDownloader::Client::Options.new(retries: retries, retry_delay: 0),
    )
    client.define_singleton_method(:connection) { connection }
    E621ExportDownloader::Export.new(
      data:   data,
      client: client,
      type:   E621ExportDownloader::Types::Posts,
      parser: ->(record) { record },
    )
  end

  def test_download_recovers_from_a_transient_failure_and_produces_a_correct_file
    connection = FlakyConnection.new(fail_times: 1, chunks: [@compressed])
    export = build_export(connection, retries: 2)
    path = export.download
    assert(File.exist?(path))
    assert_equal(@csv_content, File.read(path))
  end

  def test_download_gives_up_and_raises_after_the_retry_budget_is_exhausted
    connection = FlakyConnection.new(fail_times: 5, chunks: [@compressed])
    export = build_export(connection, retries: 1)
    assert_raises(Faraday::ConnectionFailed) { export.download }
    assert_empty(Dir.children(E621ExportDownloader::Constants::TEMP_DIR))
  end

  def test_download_instruments_a_download_notification_on_success
    connection = FlakyConnection.new(fail_times: 0, chunks: [@compressed])
    export = build_export(connection, retries: 2)
    events = []
    callback = ->(_name, _start, _finish, _id, payload) { events << payload }

    ActiveSupport::Notifications.subscribed(callback, "download.e621_export_downloader") { export.download }

    assert_equal(1, events.size)
    assert_equal("posts", events.first[:type])
    assert_equal(@compressed.bytesize, events.first[:file_size])
    assert_nil(events.first[:exception])
  end

  def test_download_instruments_a_download_notification_with_the_exception_on_failure
    connection = FlakyConnection.new(fail_times: 5, chunks: [@compressed])
    export = build_export(connection, retries: 1)
    events = []
    callback = ->(_name, _start, _finish, _id, payload) { events << payload }

    ActiveSupport::Notifications.subscribed(callback, "download.e621_export_downloader") do
      assert_raises(Faraday::ConnectionFailed) { export.download }
    end

    assert_equal(1, events.size)
    assert_equal("Faraday::ConnectionFailed", events.first[:exception]&.first)
  end
end
