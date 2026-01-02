# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.1] - 2026-01-02

### Fixed

- Use 7z for all archive formats to prevent SFX (self-extracting archive) GUI popups
- Worker count now capped to archive count (1 archive = 1 worker, not 4)
- Single archive detection fixed by forcing array context on scanner results

### Changed

- Removed unrar dependency - 7z handles all formats including .rar
- Simplified extraction tool routing (all formats use 7z)

## [1.0.0] - 2026-01-01

### Added

- Initial release of ArchiveExtractor
- Parallel extraction with configurable worker count (1-10 workers)
- Support for `.rar`, `.zip`, and `.7z` archive formats
- Multi-part archive detection and handling:
  - `.partN.rar` pattern
  - `.rNN` pattern (r00, r01, etc.)
  - `.zip.NNN` and `.7z.NNN` split patterns
  - Generic `.NNN` numbered splits
- Automatic tool detection for unrar and 7z in common installation paths
- Thread-safe logging with Mutex protection
- Colored console output for status messages (green/yellow/red)
- Queue-based processing with ConcurrentQueue
- Error handling for:
  - Password-protected archives
  - Corrupted archives
  - Insufficient disk space
  - Missing archive files
  - Already extracted content
- Auto-deletion of archives after successful extraction
- `-KeepOriginal` flag to preserve source archives
- `-Recurse` / `-r` flag for recursive directory scanning
- Exit code mapping for unrar and 7z tools
- PowerShell 5.1 support via ThreadJob module
