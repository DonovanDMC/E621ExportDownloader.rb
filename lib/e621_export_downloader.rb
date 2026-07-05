# frozen_string_literal: true

require("zeitwerk")
require("sorbet-runtime")

# Loaded eagerly (rather than left to Zeitwerk) because Bundler's gemspec evaluation already
# requires version.rb directly to read the gem version, which predefines E621ExportDownloader::Constants
# before Zeitwerk::Loader#setup runs below. That premature definition makes Zeitwerk skip autoloading
# constants.rb entirely, since it only autoloads namespaces it hasn't already seen defined.
require_relative("e621_export_downloader/constants")

loader = Zeitwerk::Loader.for_gem
loader.inflector.inflect({ "api_export_data" => "APIExportData" })
loader.ignore("#{__dir__}/e621_export_downloader/version.rb")
loader.ignore("#{__dir__}/e621_export_downloader/constants.rb")
loader.ignore("#{__dir__}/e621_export_downloader/railtie.rb")
loader.ignore("#{__dir__}/e621_export_downloader/serializers/active_job.rb")
loader.ignore("#{__dir__}/e621_export_downloader/active_record_models.rb")
loader.ignore("#{__dir__}/e621")
loader.ignore("#{__dir__}/generators")
loader.setup

require("e621_export_downloader/railtie") if defined?(Rails::Railtie)

module E621ExportDownloader
  class ResolveError < StandardError; end
end
