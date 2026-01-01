# Logger.ps1 - Thread-safe logging for ArchiveExtractor
# Uses Mutex to ensure safe concurrent writes to error.log

function Write-ThreadSafeLog {
    <#
    .SYNOPSIS
        Writes a log entry to error.log in a thread-safe manner.
    .DESCRIPTION
        Uses a global Mutex to ensure only one thread writes to the log file at a time.
        Falls back to a per-thread temporary log if mutex acquisition times out.
    .PARAMETER LogPath
        Full path to the error.log file.
    .PARAMETER FilePath
        Full path of the archive file being processed.
    .PARAMETER Message
        The message to log.
    .PARAMETER Severity
        Either 'Warning' or 'Error'.
    #>
    param (
        [Parameter(Mandatory)]
        [string]$LogPath,

        [Parameter(Mandatory)]
        [string]$FilePath,

        [Parameter(Mandatory)]
        [string]$Message,

        [Parameter(Mandatory)]
        [ValidateSet('Warning', 'Error')]
        [string]$Severity
    )

    $mutexName = "Global\ArchiveExtractorLogMutex"
    $mutex = $null
    $acquired = $false

    try {
        $mutex = New-Object System.Threading.Mutex($false, $mutexName)

        # Wait up to 10 seconds to acquire the mutex
        $acquired = $mutex.WaitOne(10000)

        if ($acquired) {
            $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
            $logEntry = "[$timestamp] [$Severity] $FilePath - $Message"
            Add-Content -Path $LogPath -Value $logEntry -Encoding UTF8
        }
        else {
            # Fallback: write to a temporary per-thread log
            $threadId = [System.Threading.Thread]::CurrentThread.ManagedThreadId
            $threadLog = "$LogPath.$threadId.tmp"
            $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
            $logEntry = "[$timestamp] [$Severity] $FilePath - $Message"
            Add-Content -Path $threadLog -Value $logEntry -Encoding UTF8
        }
    }
    finally {
        if ($acquired -and $mutex) {
            $mutex.ReleaseMutex()
        }
        if ($mutex) {
            $mutex.Dispose()
        }
    }
}

function Write-StatusMessage {
    <#
    .SYNOPSIS
        Writes a colored status message to the console in a thread-safe manner.
    .DESCRIPTION
        Uses Monitor.Enter/Exit to synchronize console output across threads.
    .PARAMETER FilePath
        Full path of the archive file being processed.
    .PARAMETER Message
        The message to display.
    .PARAMETER Severity
        'Warning' (Yellow), 'Error' (Red), or 'Success' (Green).
    .PARAMETER SyncHash
        Synchronized hashtable containing the ConsoleLock object.
    #>
    param (
        [Parameter(Mandatory)]
        [string]$FilePath,

        [Parameter(Mandatory)]
        [string]$Message,

        [Parameter(Mandatory)]
        [ValidateSet('Warning', 'Error', 'Success', 'Info')]
        [string]$Severity,

        [Parameter(Mandatory)]
        [hashtable]$SyncHash
    )

    $color = switch ($Severity) {
        'Warning' { 'Yellow' }
        'Error'   { 'Red' }
        'Success' { 'Green' }
        'Info'    { 'Cyan' }
    }

    # Use synchronized lock for console output coordination
    [System.Threading.Monitor]::Enter($SyncHash.ConsoleLock)
    try {
        $fileName = [System.IO.Path]::GetFileName($FilePath)
        Write-Host "[$Severity] " -ForegroundColor $color -NoNewline
        Write-Host "$fileName - $Message"
    }
    finally {
        [System.Threading.Monitor]::Exit($SyncHash.ConsoleLock)
    }
}

function Merge-ThreadLogs {
    <#
    .SYNOPSIS
        Merges any temporary per-thread log files into the main error.log.
    .DESCRIPTION
        Called at the end of processing to consolidate any fallback logs.
    .PARAMETER LogPath
        Full path to the main error.log file.
    #>
    param (
        [Parameter(Mandatory)]
        [string]$LogPath
    )

    $logDir = [System.IO.Path]::GetDirectoryName($LogPath)
    $logName = [System.IO.Path]::GetFileName($LogPath)

    $tempLogs = Get-ChildItem -Path $logDir -Filter "$logName.*.tmp" -ErrorAction SilentlyContinue

    foreach ($tempLog in $tempLogs) {
        $content = Get-Content -Path $tempLog.FullName -ErrorAction SilentlyContinue
        if ($content) {
            Add-Content -Path $LogPath -Value $content -Encoding UTF8
        }
        Remove-Item -Path $tempLog.FullName -Force -ErrorAction SilentlyContinue
    }
}
