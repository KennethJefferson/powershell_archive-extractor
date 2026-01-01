# WorkerPool.ps1 - Parallel worker pool management
# Uses ConcurrentQueue and ThreadJob/Runspaces for parallel extraction

function Start-ExtractionPool {
    <#
    .SYNOPSIS
        Starts parallel extraction workers.
    .DESCRIPTION
        Creates worker threads that pull archives from the queue and extract them.
        Each worker continues until queue is empty.
    .PARAMETER Queue
        Thread-safe ConcurrentQueue containing archive info objects.
    .PARAMETER WorkerCount
        Number of parallel workers (1-10).
    .PARAMETER LogPath
        Path to error.log file.
    .PARAMETER SyncHash
        Synchronized hashtable for shared state.
    .PARAMETER ScriptRoot
        Root directory of the script for importing modules.
    .OUTPUTS
        Array of Job objects.
    #>
    param (
        [Parameter(Mandatory)]
        [System.Collections.Concurrent.ConcurrentQueue[PSCustomObject]]$Queue,

        [Parameter(Mandatory)]
        [ValidateRange(1, 10)]
        [int]$WorkerCount,

        [Parameter(Mandatory)]
        [string]$LogPath,

        [Parameter(Mandatory)]
        [hashtable]$SyncHash,

        [Parameter(Mandatory)]
        [string]$ScriptRoot
    )

    $workerScript = {
        param (
            $Queue,
            $LogPath,
            $SyncHash,
            $ScriptRoot
        )

        # Import required functions
        . "$ScriptRoot\Modules\Components\Logger.ps1"
        . "$ScriptRoot\Modules\Components\ExitCodeMapper.ps1"
        . "$ScriptRoot\Modules\Components\MultiPartDetector.ps1"
        . "$ScriptRoot\Modules\Components\Extractor.ps1"

        $item = $null
        $processedCount = 0

        while ($Queue.TryDequeue([ref]$item)) {
            try {
                # Extract the archive
                $result = Invoke-ArchiveExtraction -ArchiveInfo $item -LogPath $LogPath -SyncHash $SyncHash

                # Delete archive on success if KeepOriginal is false
                if ($result.Success -and -not $SyncHash.KeepOriginal) {
                    Remove-ArchiveFiles -ArchiveInfo $item
                }
            }
            catch {
                # Log unexpected error
                try {
                    Write-ThreadSafeLog -LogPath $LogPath `
                        -FilePath $item.FullPath `
                        -Message "Unexpected worker error: $_" `
                        -Severity 'Error'
                }
                catch {
                    # Fallback if logging fails
                }
            }
            finally {
                $processedCount++
                # Emit progress to output stream for main thread to collect
                Write-Output "PROGRESS:1"
            }
        }

        # Return final count for this worker
        return $processedCount
    }

    # Start worker jobs
    $jobs = @()
    for ($i = 1; $i -le $WorkerCount; $i++) {
        $job = Start-ThreadJob -ScriptBlock $workerScript `
            -ArgumentList $Queue, $LogPath, $SyncHash, $ScriptRoot `
            -Name "ArchiveWorker_$i"

        $jobs += $job
    }

    return $jobs
}

function Start-ProgressMonitor {
    <#
    .SYNOPSIS
        Starts a background job that monitors and displays progress.
    .DESCRIPTION
        Polls the SyncHash for completed count and updates Write-Progress.
    .PARAMETER SyncHash
        Synchronized hashtable with CompletedCount and TotalCount.
    .PARAMETER TotalCount
        Total number of archives to process.
    .OUTPUTS
        Job object for the progress monitor.
    #>
    param (
        [Parameter(Mandatory)]
        [hashtable]$SyncHash,

        [Parameter(Mandatory)]
        [int]$TotalCount
    )

    $progressScript = {
        param ($SyncHash, $TotalCount)

        while ($SyncHash.CompletedCount -lt $TotalCount -and -not $SyncHash.Cancelled) {
            $completed = $SyncHash.CompletedCount
            $percentage = if ($TotalCount -gt 0) {
                [math]::Floor(($completed / $TotalCount) * 100)
            }
            else { 0 }

            Write-Progress -Activity "Extracting Archives" `
                -Status "Completed $completed of $TotalCount" `
                -PercentComplete $percentage `
                -Id 1

            Start-Sleep -Milliseconds 250
        }

        # Final progress update
        Write-Progress -Activity "Extracting Archives" `
            -Status "Completed $TotalCount of $TotalCount" `
            -PercentComplete 100 `
            -Id 1

        Start-Sleep -Milliseconds 500
        Write-Progress -Activity "Extracting Archives" -Completed -Id 1
    }

    $job = Start-ThreadJob -ScriptBlock $progressScript `
        -ArgumentList $SyncHash, $TotalCount `
        -Name "ProgressMonitor"

    return $job
}

function Initialize-SyncHash {
    <#
    .SYNOPSIS
        Creates an initialized synchronized hashtable for worker coordination.
    .PARAMETER TotalCount
        Total number of archives to process.
    .PARAMETER KeepOriginal
        Whether to keep original archives after extraction.
    .PARAMETER UnrarPath
        Full path to unrar executable.
    .PARAMETER SevenZipPath
        Full path to 7z executable.
    .OUTPUTS
        Synchronized hashtable.
    #>
    param (
        [Parameter(Mandatory)]
        [int]$TotalCount,

        [bool]$KeepOriginal = $false,

        [string]$UnrarPath = '',

        [string]$SevenZipPath = ''
    )

    return [hashtable]::Synchronized(@{
        CompletedCount = 0
        TotalCount     = $TotalCount
        Cancelled      = $false
        KeepOriginal   = $KeepOriginal
        ConsoleLock    = [object]::new()
        UnrarPath      = $UnrarPath
        SevenZipPath   = $SevenZipPath
    })
}

function Initialize-ArchiveQueue {
    <#
    .SYNOPSIS
        Creates and populates a thread-safe queue with archive info.
    .PARAMETER Archives
        Array of archive info objects from scanner.
    .OUTPUTS
        ConcurrentQueue populated with archive objects.
    #>
    param (
        [Parameter(Mandatory)]
        [array]$Archives
    )

    $queue = [System.Collections.Concurrent.ConcurrentQueue[PSCustomObject]]::new()

    foreach ($archive in $Archives) {
        $queue.Enqueue($archive)
    }

    return $queue
}

function Wait-ExtractionComplete {
    <#
    .SYNOPSIS
        Waits for all extraction workers to complete with live progress.
    .PARAMETER WorkerJobs
        Array of worker job objects.
    .PARAMETER ProgressJob
        Progress monitor job object (unused, kept for compatibility).
    .PARAMETER SyncHash
        Synchronized hashtable.
    #>
    param (
        [Parameter(Mandatory)]
        [array]$WorkerJobs,

        [Parameter(Mandatory)]
        $ProgressJob,

        [Parameter(Mandatory)]
        [hashtable]$SyncHash
    )

    $totalCount = $SyncHash.TotalCount
    $completedCount = 0

    # Wait for all workers to complete
    $WorkerJobs | Wait-Job | Out-Null

    # Collect all output from completed jobs
    foreach ($job in $WorkerJobs) {
        $output = Receive-Job -Job $job -ErrorAction SilentlyContinue
        if ($output) {
            $progressItems = @($output | Where-Object { $_ -match '^PROGRESS:' })
            $completedCount += $progressItems.Count
        }
    }

    # Store final count in SyncHash for summary
    $SyncHash.CompletedCount = $completedCount

    # Final progress update
    Write-Progress -Activity "Extracting Archives" `
        -Status "Completed $completedCount of $totalCount" `
        -PercentComplete 100 `
        -Id 1
    Start-Sleep -Milliseconds 300
    Write-Progress -Activity "Extracting Archives" -Completed -Id 1

    # Signal progress monitor to stop and cleanup
    $SyncHash.Cancelled = $true
    $ProgressJob | Stop-Job -ErrorAction SilentlyContinue
    $ProgressJob | Remove-Job -Force -ErrorAction SilentlyContinue
    $WorkerJobs | Remove-Job -Force
}
