# frozen_string_literal: true

require("minitest/autorun")
require("digest")
require("fileutils")
require("zlib")
require("e621_export_downloader")

module ExportTestHelpers
  # Stands in for a Faraday::Connection, driving the same #get(url) { |req| req.options.on_data = ... }
  # streaming contract that Export#download relies on, without touching the network.
  class FakeConnection
    def initialize(chunks)
      @chunks = chunks
    end

    def get(_url)
      req = Struct.new(:options).new(Struct.new(:on_data).new)
      yield(req)

      received = 0
      @chunks.each do |chunk|
        received += chunk.bytesize
        req.options.on_data.call(chunk, received)
      end

      Struct.new(:status, :reason_phrase, :success?).new(200, "OK", true)
    end

    def head(_url)
      Struct.new(:success?).new(true)
    end
  end
end

class ExportChecksumTest < Minitest::Test
  include(ExportTestHelpers)

  def setup
    @csv_content = "id,name\n1,foo\n"
    @compressed = Zlib.gzip(@csv_content)
    @checksum = Digest::SHA256.hexdigest(@compressed)
    # split across chunks to exercise streaming, matching how a real download arrives
    midpoint = @compressed.bytesize / 2
    @chunks = [@compressed.byteslice(0, midpoint), @compressed.byteslice(midpoint..)]
  end

  def teardown
    FileUtils.rm_rf(E621ExportDownloader::Constants::TEMP_DIR)
  end

  def build_export(checksum:, validate_checksum:)
    data = E621ExportDownloader::APIExportData.new(
      name:       E621ExportDownloader::Types::Posts,
      file_name:  "posts-checksum-test.csv",
      file_size:  @compressed.bytesize,
      checksum:   checksum,
      updated_at: "2026-01-01",
      url:        "https://example.com/posts.csv.gz",
    )
    client = E621ExportDownloader::Client.new(
      E621ExportDownloader::Client::Options.new(validate_checksum: validate_checksum),
    )
    chunks = @chunks
    client.define_singleton_method(:connection) { FakeConnection.new(chunks) }
    E621ExportDownloader::Export.new(
      data:   data,
      client: client,
      type:   E621ExportDownloader::Types::Posts,
      parser: ->(record) { record },
    )
  end

  def test_download_succeeds_when_checksum_matches_and_validation_is_enabled
    export = build_export(checksum: @checksum, validate_checksum: true)
    path = export.download
    assert(File.exist?(path))
    assert_equal(@csv_content, File.read(path))
  end

  def test_download_raises_and_removes_the_file_when_checksum_does_not_match
    export = build_export(checksum: "0" * 64, validate_checksum: true)
    error = assert_raises(E621ExportDownloader::ResolveError) { export.download }
    assert_match(/Checksum mismatch/, error.message)
    assert_empty(Dir.children(E621ExportDownloader::Constants::TEMP_DIR))
  end

  def test_download_ignores_checksum_mismatch_when_validation_is_disabled
    export = build_export(checksum: "0" * 64, validate_checksum: false)
    path = export.download
    assert(File.exist?(path))
  end
end
