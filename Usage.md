# Usage Guide

## Basic Usage

### Extract Archives in a Single Directory

```powershell
.\ArchiveExtractor.ps1 -Path "D:\Downloads"
```

This scans `D:\Downloads` (non-recursive) and extracts all found archives using 4 parallel workers.

### Recursive Extraction

```powershell
.\ArchiveExtractor.ps1 -Path "D:\VideosCourses" -Recurse
# or
.\ArchiveExtractor.ps1 -Path "D:\VideosCourses" -r
```

Scans all subdirectories for archives.

### Adjust Worker Count

```powershell
# Maximum parallelism (10 workers)
.\ArchiveExtractor.ps1 -Path "D:\Downloads" -Workers 10

# Single-threaded (for debugging or low-resource systems)
.\ArchiveExtractor.ps1 -Path "D:\Downloads" -Workers 1
```

### Keep Original Archives

By default, archives are deleted after successful extraction. To keep them:

```powershell
.\ArchiveExtractor.ps1 -Path "D:\Downloads" -KeepOriginal
```

## Supported Archive Formats

| Format | Tool Used | Extensions |
|--------|-----------|------------|
| RAR | unrar | `.rar`, `.r00`, `.r01`, etc. |
| ZIP | 7z | `.zip` |
| 7-Zip | 7z | `.7z` |
| Split | 7z | `.001`, `.002`, `.zip.001`, `.7z.001` |

## Multi-Part Archive Handling

The tool automatically detects multi-part archives and only queues the first part:

| Pattern | First Part | Subsequent Parts |
|---------|------------|------------------|
| `.part1.rar`, `.part2.rar` | `.part1.rar` | Skipped |
| `.r00`, `.r01`, `.r02` | `.rar` (main file) | Skipped |
| `.zip.001`, `.zip.002` | `.zip.001` | Skipped |
| `.7z.001`, `.7z.002` | `.7z.001` | Skipped |
| `.001`, `.002`, `.003` | `.001` | Skipped |

### Missing Parts Detection

If a multi-part archive is missing subsequent parts, it will be skipped with a warning:

```
[Warning] Archive.part1.rar - Multi-part archives will be manually handled by user, skipping...
```

## Extraction Output Structure

Archives are extracted to a subfolder named after the archive:

```
D:\Downloads\
├── Course.rar           # Original (deleted after extraction)
└── Course\              # Created extraction folder
    ├── video1.mp4
    ├── video2.mp4
    └── resources\
```

For multi-part archives, the folder uses the base name:

```
D:\Downloads\
├── BigFile.part1.rar    # Deleted
├── BigFile.part2.rar    # Deleted
├── BigFile.part3.rar    # Deleted
└── BigFile\             # Extracted contents
    └── contents...
```

## Error Log Format

Errors are written to `error.log` in the script directory:

```
[2024-01-15 14:32:45] [Warning] D:\Downloads\Protected.rar - Passworded archives will be manually handled by user, skipping...
[2024-01-15 14:32:46] [Error] D:\Downloads\Corrupted.zip - Archive may be corrupted, handle manually
```

## Common Scenarios

### Processing Video Course Archives

```powershell
# Recursively extract all course archives, maximum speed
.\ArchiveExtractor.ps1 -Path "E:\Courses" -r -Workers 10
```

### Safe Extraction (Keep Originals)

```powershell
# Extract but keep original files for verification
.\ArchiveExtractor.ps1 -Path "D:\Important" -KeepOriginal -Workers 4
```

### Low Resource Mode

```powershell
# Single worker for systems with limited resources
.\ArchiveExtractor.ps1 -Path "D:\Archives" -Workers 1
```

## Troubleshooting

### "unrar not found" Error

The tool checks these locations:
- System PATH
- `C:\Program Files\WinRAR\UnRAR.exe`
- `C:\Program Files (x86)\WinRAR\UnRAR.exe`
- `C:\MyTools\unrar.exe`

Install WinRAR or add your unrar location to PATH.

### "7z not found" Error

The tool checks these locations:
- System PATH
- `C:\Program Files\7-Zip\7z.exe`
- `C:\Program Files (x86)\7-Zip\7z.exe`

Install 7-Zip from https://www.7-zip.org/

### ThreadJob Module Missing (PowerShell 5.1)

```powershell
Install-Module ThreadJob -Scope CurrentUser -Force
```

### Archives Not Being Detected

Ensure the file extensions are standard:
- `.rar`, `.zip`, `.7z` for single archives
- `.part1.rar`, `.001`, etc. for multi-part
