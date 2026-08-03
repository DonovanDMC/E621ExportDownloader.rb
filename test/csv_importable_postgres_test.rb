# frozen_string_literal: true

require("minitest/autorun")
require("tempfile")
require("active_record")
require("e621_export_downloader")
require("e621/csv_importable")
require("e621/row_count")

class CsvImportablePostgresTestModel < ActiveRecord::Base
  extend(E621::CsvImportable)

  self.table_name = "import_index_test_tags"
  self.record_timestamps = false
end

class CsvImportablePostgresTest < Minitest::Test
  INDEX_NAME = "index_import_index_test_tags_on_name"

  def setup
    skip("set E621_TEST_DATABASE_URL to run PostgreSQL import tests") unless ENV["E621_TEST_DATABASE_URL"]

    ActiveRecord::Base.establish_connection(ENV.fetch("E621_TEST_DATABASE_URL"))
    @tempfiles = []
    setup_schema
  end

  def teardown
    return unless ENV["E621_TEST_DATABASE_URL"]

    connection.execute("DROP TABLE IF EXISTS import_index_test_tags")
    connection.execute("DROP TABLE IF EXISTS e621.row_counts")
    @tempfiles&.each(&:unlink)
  end

  def test_recreate_indexes_restores_postgres_indexes_after_successful_import
    count = CsvImportablePostgresTestModel.import_from_csv(csv_file(successful_csv), truncate: true, recreate_indexes: true, chunk_bytes: 8)

    assert_equal(2, count)
    assert_equal(2, CsvImportablePostgresTestModel.count)
    assert_index_exists
  end

  def test_recreate_indexes_restores_postgres_indexes_after_import_error
    error = assert_raises(StandardError) do
      CsvImportablePostgresTestModel.import_from_csv(csv_file(invalid_csv), truncate: true, recreate_indexes: true, chunk_bytes: 8)
    end

    assert_match(/COPY|missing data|extra data|invalid input/i, error.message)
    assert_index_exists
  end

  private

  def setup_schema
    connection.execute("CREATE SCHEMA IF NOT EXISTS e621")
    connection.execute(<<~SQL)
      CREATE TABLE IF NOT EXISTS e621.row_counts (
        table_name varchar PRIMARY KEY,
        count bigint NOT NULL DEFAULT 0
      )
    SQL
    connection.execute("DROP TABLE IF EXISTS import_index_test_tags")
    connection.execute(<<~SQL)
      CREATE TABLE import_index_test_tags (
        id bigint PRIMARY KEY,
        name text NOT NULL,
        post_count integer NOT NULL
      )
    SQL
    connection.execute("CREATE INDEX #{INDEX_NAME} ON import_index_test_tags (name)")
  end

  def successful_csv
    <<~CSV
      id,name,post_count
      1,alpha,10
      2,beta,20
    CSV
  end

  def invalid_csv
    <<~CSV
      id,name,post_count
      1,alpha
    CSV
  end

  def csv_file(content)
    file = Tempfile.new(["e621-import", ".csv"])
    file.write(content)
    file.close
    @tempfiles << file
    file.path
  end

  def assert_index_exists
    assert(index_exists?, "expected PostgreSQL index #{INDEX_NAME} to exist")
  end

  def index_exists?
    connection.select_value(<<~SQL)
      SELECT EXISTS (
        SELECT 1
        FROM pg_class c
        JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE c.relkind = 'i'
          AND c.relname = #{connection.quote(INDEX_NAME)}
      )
    SQL
  end

  def connection
    ActiveRecord::Base.connection
  end
end
