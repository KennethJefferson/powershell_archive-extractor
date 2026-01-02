<#
.SYNOPSIS
    Parallel Archive Extractor - Extracts .rar, .zip, and .7z archives using multiple workers.

.DESCRIPTION
    Scans a directory for archive files and extracts them in parallel using a configurable
    number of worker threads (1-10). Supports multi-part archives, automatic deletion after
    extraction, and comprehensive error logging.

.PARAMETER Path
    Root directory to scan for archive files. Required.

.PARAMETER Recurse
    Include subdirectories in the scan. Alias: -r

.PARAMETER Workers
    Number of parallel extraction workers (1-10). Default: 4.

.PARAMETER KeepOriginal
    Keep original archive files after successful extraction. Default: delete after extraction.

.EXAMPLE
    .\ArchiveExtractor.ps1 -Path "D:\Downloads"
    Scans D:\Downloads (non-recursive) and extracts archives with 4 workers.

.EXAMPLE
    .\ArchiveExtractor.ps1 -Path "D:\Downloads" -r -Workers 8
    Recursively scans D:\Downloads and extracts with 8 parallel workers.

.EXAMPLE
    .\ArchiveExtractor.ps1 -Path "D:\Downloads" -Recurse -Workers 10 -KeepOriginal
    Maximum parallelism, keeps original archives after extraction.

.NOTES
    Requires:
    - PowerShell 7.0+ (or 5.1 with ThreadJob module)
    - unrar in PATH (for .rar files)
    - 7z in PATH (for .zip, .7z files)

    Error handling:
    - Passworded archives: Skipped with warning (yellow)
    - Multi-part incomplete: Skipped with error (red)
    - Already extracted: Skipped with warning (yellow)
    - Corrupted: Skipped with error (red)
    - Disk space: Skipped with error (red)

    All errors logged to: <script_location>\error.log
#>

#Requires -Version 5.1

[CmdletBinding()]
param (
    [Parameter(Mandatory = $true, Position = 0, HelpMessage = "Root directory to scan for archives")]
    [ValidateScript({
        if (Test-Path $_ -PathType Container) { $true }
        else { throw "Path '$_' does not exist or is not a directory." }
    })]
    [string]$Path,

    [Parameter(Mandatory = $false, HelpMessage = "Scan subdirectories recursively")]
    [Alias('r')]
    [switch]$Recurse,

    [Parameter(Mandatory = $false, HelpMessage = "Number of parallel workers (1-10)")]
    [ValidateRange(1, 10)]
    [int]$Workers = 4,

    [Parameter(Mandatory = $false, HelpMessage = "Keep original archive after successful extraction")]
    [switch]$KeepOriginal
)

# Ensure ThreadJob module is available (for PowerShell 5.1)
if ($PSVersionTable.PSVersion.Major -lt 7) {
    if (-not (Get-Module -ListAvailable -Name ThreadJob)) {
        Write-Error "ThreadJob module is required for PowerShell 5.1. Install with: Install-Module ThreadJob -Scope CurrentUser"
        exit 1
    }
    Import-Module ThreadJob -ErrorAction Stop
}

# Initialize paths
$ScriptRoot = $PSScriptRoot
$LogPath = Join-Path $ScriptRoot "error.log"

# Import component modules
try {
    . "$ScriptRoot\Modules\Components\Logger.ps1"
    . "$ScriptRoot\Modules\Components\ExitCodeMapper.ps1"
    . "$ScriptRoot\Modules\Components\MultiPartDetector.ps1"
    . "$ScriptRoot\Modules\Components\Scanner.ps1"
    . "$ScriptRoot\Modules\Components\Extractor.ps1"
    . "$ScriptRoot\Modules\Components\WorkerPool.ps1"
}
catch {
    Write-Error "Failed to import modules: $_"
    exit 1
}

# Verify extraction tools exist
Write-Host "Checking extraction tools..." -ForegroundColor Cyan

# Check for unrar/UnRAR in PATH or common locations
$unrarPath = Get-Command 'unrar' -ErrorAction SilentlyContinue
if (-not $unrarPath) {
    $unrarPath = Get-Command 'UnRAR' -ErrorAction SilentlyContinue
}
if (-not $unrarPath) {
    # Check common installation locations
    $commonPaths = @(
        'C:\Program Files\WinRAR\UnRAR.exe',
        'C:\Program Files (x86)\WinRAR\UnRAR.exe',
        'C:\MyTools\unrar.exe',
        'C:\MyTools\unrar'
    )
    foreach ($p in $commonPaths) {
        if (Test-Path $p) {
            $unrarPath = [PSCustomObject]@{ Source = $p }
            break
        }
    }
}

# Check for 7z in PATH or common locations
$sevenZipPath = Get-Command '7z' -ErrorAction SilentlyContinue
if (-not $sevenZipPath) {
    $commonPaths = @(
        'C:\Program Files\7-Zip\7z.exe',
        'C:\Program Files (x86)\7-Zip\7z.exe'
    )
    foreach ($p in $commonPaths) {
        if (Test-Path $p) {
            $sevenZipPath = [PSCustomObject]@{ Source = $p }
            break
        }
    }
}

if (-not $unrarPath) {
    Write-Error "unrar/UnRAR not found. Checked PATH and common locations."
    Write-Error "Install WinRAR or unrar and ensure it's accessible."
    exit 1
}

if (-not $sevenZipPath) {
    Write-Error "7z not found. Please install 7-Zip."
    Write-Error "Download from: https://www.7-zip.org/"
    exit 1
}

# Store paths globally for use by Extractor
$script:UnrarExePath = $unrarPath.Source
$script:SevenZipExePath = $sevenZipPath.Source

Write-Host "  unrar: $($unrarPath.Source)" -ForegroundColor Green
Write-Host "  7z:    $($sevenZipPath.Source)" -ForegroundColor Green

# Resolve full path
$Path = (Resolve-Path $Path).Path

Write-Host ""
Write-Host "Configuration:" -ForegroundColor Cyan
Write-Host "  Scan path:    $Path"
Write-Host "  Recursive:    $Recurse"
Write-Host "  Workers:      $Workers"
Write-Host "  Keep originals: $KeepOriginal"
Write-Host "  Log file:     $LogPath"
Write-Host ""

# Initialize SyncHash early for scanner output
$tempSyncHash = [hashtable]::Synchronized(@{
    CompletedCount = 0
    TotalCount     = 0
    Cancelled      = $false
    KeepOriginal   = $KeepOriginal
    ConsoleLock    = [object]::new()
    UnrarPath      = $script:UnrarExePath
    SevenZipPath   = $script:SevenZipExePath
})

# Scan for archives
Write-Host "Scanning for archives..." -ForegroundColor Cyan
$archives = @(Get-ArchiveFiles -Path $Path -Recurse:$Recurse -LogPath $LogPath -SyncHash $tempSyncHash)

if ($archives.Count -eq 0) {
    Write-Host "No archives found to process." -ForegroundColor Yellow
    exit 0
}

Write-Host "Found $($archives.Count) archive(s) to process." -ForegroundColor Green
Write-Host ""

# Initialize synchronized data structures
$SyncHash = Initialize-SyncHash -TotalCount $archives.Count -KeepOriginal $KeepOriginal `
    -UnrarPath $script:UnrarExePath -SevenZipPath $script:SevenZipExePath

# Create concurrent queue
$Queue = Initialize-ArchiveQueue -Archives $archives

# Start progress monitor
$progressJob = Start-ProgressMonitor -SyncHash $SyncHash -TotalCount $archives.Count

# Cap worker count to archive count (no point having more workers than archives)
$actualWorkers = [Math]::Max(1, [Math]::Min($Workers, $archives.Count))

# Start worker pool
Write-Host "Starting $actualWorkers extraction worker(s)..." -ForegroundColor Cyan
Write-Host ""

$workerJobs = Start-ExtractionPool `
    -Queue $Queue `
    -WorkerCount $actualWorkers `
    -LogPath $LogPath `
    -SyncHash $SyncHash `
    -ScriptRoot $ScriptRoot

# Wait for completion
Wait-ExtractionComplete -WorkerJobs $workerJobs -ProgressJob $progressJob -SyncHash $SyncHash

# Merge any temporary thread logs
Merge-ThreadLogs -LogPath $LogPath

# Summary
Write-Host ""
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "         Extraction Complete!          " -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Processed: $($SyncHash.CompletedCount) of $($archives.Count) archives"

if (Test-Path $LogPath) {
    $logContent = Get-Content $LogPath -ErrorAction SilentlyContinue
    $errorCount = ($logContent | Measure-Object -Line).Lines

    if ($errorCount -gt 0) {
        $errors = ($logContent | Where-Object { $_ -match '\[Error\]' } | Measure-Object).Count
        $warnings = ($logContent | Where-Object { $_ -match '\[Warning\]' } | Measure-Object).Count

        Write-Host ""
        if ($errors -gt 0) {
            Write-Host "Errors:   $errors" -ForegroundColor Red
        }
        if ($warnings -gt 0) {
            Write-Host "Warnings: $warnings" -ForegroundColor Yellow
        }
        Write-Host ""
        Write-Host "See error.log for details: $LogPath" -ForegroundColor Gray
    }
}

Write-Host ""
