# Changelog

## [0.0.20] - 2026-08-22

### Added
- Instrument ActiveSupport::Notifications events around the gem's major operations, so callers can observe/track progress without new callback params: `truncate.e621_export_downloader`, `drop_index.e621_export_downloader`, `copy.e621_export_downloader`, and `create_index.e621_export_downloader` (`import_from_csv`'s truncate/index-drop/COPY/index-rebuild phases — `create_index` in particular enables a live "N of M indexes done" progress counter, since Postgres itself only exposes progress for whichever *one* index is currently mid-build); `download.e621_export_downloader` (`Export#download`'s network fetch, including the exception on a failed download); `retry.e621_export_downloader` (`Client#with_retries`, once per retried attempt)

## [0.0.19] - 2026-08-03

_0.0.19_

## [0.0.18] - 2026-07-02

_0.0.18_

## [0.0.17] - 2026-06-29

_0.0.17_

## [0.0.16] - 2026-06-24

### Added
- Add new dbexport fields (from: e621ng/e621ng#2181, pending: e621ng/e621ng#2222)

## [0.0.15] - 2026-06-14

### Added
- Add method to track download progress

## [0.0.14] - 2026-06-14

### Changed
- optimize csv import

## [0.0.13] - 2026-06-13

### Added
- Add stored row count & text indexes

## [0.0.12] - 2026-06-12

### Fixed
- Fix post versions missing post_id

## [0.0.11] - 2026-06-12

### Fixed
- Fix csv import

## [0.0.10] - 2026-06-12

### Fixed
- Fix models

## [0.0.9] - 2026-06-12

### Fixed
- Fix parsing

## [0.0.8] - 2026-06-12

### Added
- Add csv import function to models

## [0.0.7] - 2026-06-12

### Fixed
- Fix railtie

## [0.0.6] - 2026-06-12

_Rails Migration & models_

## [0.0.5] - 2026-06-12

_force republish_

## [0.0.4] - 2026-06-12

_db export changes_

## [0.0.3] - 2026-05-19

### Added
- Add activejob serializer

## [0.0.2] - 2026-05-05

### Fixed
- Fix Types serialization

## [0.0.1] - 2026-05-05

_Initial Commit_
