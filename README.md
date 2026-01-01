# ArchiveExtractor

A PowerShell parallel archive extraction tool that processes `.rar`, `.zip`, and `.7z` archives using configurable worker threads.

## Features

- **Parallel Processing**: Up to 10 concurrent extraction workers
- **Queue-Based**: Workers continuously process archives from a shared queue
- **Multi-Part Support**: Automatically detects and handles split archives (`.part1.rar`, `.r00`, `.001`, etc.)
- **Auto-Cleanup**: Optionally deletes archives after successful extraction
- **Comprehensive Logging**: Thread-safe error logging with colored console output
- **Smart Tool Detection**: Automatically finds `unrar` and `7z` in common installation paths

## Requirements

- **PowerShell**: 7.0+ (or 5.1 with ThreadJob module)
- **unrar**: For `.rar` files - [WinRAR](https://www.rarlab.com/download.htm)
- **7-Zip**: For `.zip` and `.7z` files - [7-Zip](https://www.7-zip.org/)

### Installing ThreadJob for PowerShell 5.1

```powershell
Install-Module ThreadJob -Scope CurrentUser
```

## Quick Start

```powershell
# Extract all archives in a folder (4 workers, non-recursive)
.\ArchiveExtractor.ps1 -Path "D:\Downloads"

# Recursive scan with 8 workers
.\ArchiveExtractor.ps1 -Path "D:\Downloads" -r -Workers 8

# Keep original archives after extraction
.\ArchiveExtractor.ps1 -Path "D:\Downloads" -Recurse -KeepOriginal
```

## Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `-Path` | String | Required | Directory to scan for archives |
| `-Recurse` / `-r` | Switch | False | Include subdirectories |
| `-Workers` | Int (1-10) | 4 | Number of parallel workers |
| `-KeepOriginal` | Switch | False | Keep archives after extraction |

## Extraction Behavior

- Archives are extracted to a subfolder with the archive's name
- Example: `MyArchive.zip` → `MyArchive\<contents>`
- Multi-part archives: Only the first part is queued; all parts are deleted on success

## Error Handling

| Condition | Console | Action |
|-----------|---------|--------|
| Password protected | Yellow | Skip, log warning |
| Already extracted | Yellow | Skip, log warning |
| Multi-part incomplete | Yellow | Skip, log warning |
| Corrupted archive | Red | Skip, log error |
| Disk space full | Red | Skip, log error |
| Missing archive | Red | Skip, log error |

All errors are logged to `error.log` in the script directory.

## Documentation

- [Usage Guide](Usage.md) - Detailed usage examples and scenarios
- [Changelog](Changelog.md) - Version history

## License

MIT License
