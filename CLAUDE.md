# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

PowerShell parallel archive extractor that scans directories for archive files (.rar, .zip, .7z) and extracts them using configurable worker threads (1-10). Uses a queue-based system where workers continuously process archives until the queue is empty.

## Commands

```powershell
# Basic extraction (4 workers, non-recursive)
.\ArchiveExtractor.ps1 -Path "D:\Downloads"

# Recursive scan with 8 workers
.\ArchiveExtractor.ps1 -Path "D:\Downloads" -r -Workers 8

# Keep original archives after extraction
.\ArchiveExtractor.ps1 -Path "D:\Downloads" -Recurse -Workers 10 -KeepOriginal
```

## Requirements

- PowerShell 7.0+ (or 5.1 with ThreadJob module: `Install-Module ThreadJob -Scope CurrentUser`)
- `unrar` in PATH (for .rar files) - auto-detected in common locations including `C:\Program Files\WinRAR\UnRAR.exe`
- `7z` in PATH (for .zip, .7z files) - auto-detected in `C:\Program Files\7-Zip\7z.exe`

## Architecture

The application follows a modular component architecture with ThreadJob-based parallelism:

```
ArchiveExtractor.ps1          # Entry point: CLI params, tool detection, orchestration
└── Modules/Components/
    ├── Scanner.ps1           # Directory scanning, archive discovery, multi-part filtering
    ├── MultiPartDetector.ps1 # Pattern recognition for split archives (.partN.rar, .rNN, .NNN)
    ├── Extractor.ps1         # Core extraction: tool routing (unrar/7z), error detection
    ├── WorkerPool.ps1        # ThreadJob pool, ConcurrentQueue, progress tracking
    ├── Logger.ps1            # Mutex-protected thread-safe logging to error.log
    └── ExitCodeMapper.ps1    # Exit code → error type mapping for unrar/7z
```

### Data Flow

1. **Scanner** finds archives, uses **MultiPartDetector** to filter (only queue first parts)
2. Archives are loaded into a **ConcurrentQueue**
3. **WorkerPool** spawns N ThreadJob workers that dequeue and call **Extractor**
4. **Extractor** routes to unrar/7z, captures output, uses **ExitCodeMapper** to classify results
5. **Logger** writes errors/warnings with mutex protection; console output uses Monitor locks

### Multi-Part Archive Patterns

Supported patterns (detected in MultiPartDetector.ps1):
- `.part1.rar, .part2.rar` - Only queue `.part1.rar`
- `.zip.001, .zip.002` - Only queue `.001`
- `.7z.001, .7z.002` - Only queue `.001`
- `.rar + .r00, .r01` - Queue the `.rar` file
- Generic `.001, .002, .003` splits

### Error Handling

All errors are logged to `error.log` in the script directory:
- **Yellow warnings**: Password-protected, already extracted, multi-part incomplete
- **Red errors**: Corrupted, disk space, missing files

Archives are extracted to a subfolder named after the archive in the same directory.
