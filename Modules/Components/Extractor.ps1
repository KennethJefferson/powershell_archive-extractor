# Extractor.ps1 - Core extraction logic using unrar and 7z
# Wraps extraction tools and handles error detection

function Invoke-ArchiveExtraction {
    <#
    .SYNOPSIS
        Extracts a single archive file.
    .DESCRIPTION
        Determines the appropriate tool (unrar or 7z), creates extraction folder,
        runs extraction, analyzes results, and handles errors.
    .PARAMETER ArchiveInfo
        PSCustomObject with FullPath, Extension, MultiPartInfo properties.
    .PARAMETER LogPath
        Path to error.log file.
    .PARAMETER SyncHash
        Synchronized hashtable for thread-safe operations.
    .OUTPUTS
        Hashtable with Success (bool) and Reason (string).
    #>
    param (
        [Parameter(Mandatory)]
        [PSCustomObject]$ArchiveInfo,

        [Parameter(Mandatory)]
        [string]$LogPath,

        [Parameter(Mandatory)]
        [hashtable]$SyncHash
    )

    $archivePath = $ArchiveInfo.FullPath
    $archiveDir = [System.IO.Path]::GetDirectoryName($archivePath)

    # Validate file still exists
    if (-not (Test-Path $archivePath)) {
        Write-StatusMessage -FilePath $archivePath `
            -Message "You may be missing an archive file, handle manually" `
            -Severity 'Error' `
            -SyncHash $SyncHash

        Write-ThreadSafeLog -LogPath $LogPath `
            -FilePath $archivePath `
            -Message "You may be missing an archive file, handle manually" `
            -Severity 'Error'

        return @{ Success = $false; Reason = 'MissingFile' }
    }

    # Determine extraction folder name
    $archiveName = if ($ArchiveInfo.MultiPartInfo.IsMultiPart) {
        $ArchiveInfo.MultiPartInfo.BaseName
    }
    else {
        [System.IO.Path]::GetFileNameWithoutExtension($archivePath)
    }

    $extractDir = Join-Path $archiveDir $archiveName

    # Check if extraction folder already exists with files
    if ((Test-Path $extractDir) -and (Get-ChildItem $extractDir -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1)) {
        Write-StatusMessage -FilePath $archivePath `
            -Message "Extracted file(s) already exist, skipping..." `
            -Severity 'Warning' `
            -SyncHash $SyncHash

        Write-ThreadSafeLog -LogPath $LogPath `
            -FilePath $archivePath `
            -Message "Extracted file(s) already exist, skipping..." `
            -Severity 'Warning'

        return @{ Success = $false; Reason = 'AlreadyExists' }
    }

    # Create extraction directory
    if (-not (Test-Path $extractDir)) {
        try {
            New-Item -ItemType Directory -Path $extractDir -Force | Out-Null
        }
        catch {
            Write-StatusMessage -FilePath $archivePath `
                -Message "You are out of disk space, handle it" `
                -Severity 'Error' `
                -SyncHash $SyncHash

            Write-ThreadSafeLog -LogPath $LogPath `
                -FilePath $archivePath `
                -Message "You are out of disk space, handle it" `
                -Severity 'Error'

            return @{ Success = $false; Reason = 'DiskSpace' }
        }
    }

    # Determine extraction tool based on extension
    $extension = $ArchiveInfo.Extension.ToLower()
    $toolType = switch -Regex ($extension) {
        '\.rar$'        { 'unrar' }
        '\.r\d{2,}$'    { 'unrar' }
        '\.zip$'        { '7z' }
        '\.7z$'         { '7z' }
        '\.zip\.\d{3}$' { '7z' }
        '\.7z\.\d{3}$'  { '7z' }
        '\.\d{3}$'      { '7z' }      # Default for numbered splits
        default         { '7z' }
    }

    # Get full tool path from SyncHash
    $toolPath = switch ($toolType) {
        'unrar' { $SyncHash.UnrarPath }
        '7z'    { $SyncHash.SevenZipPath }
    }

    # Build command arguments
    $arguments = switch ($toolType) {
        'unrar' {
            # x = extract with paths, -y = assume yes, -o+ = overwrite
            "x -y -o+ `"$archivePath`" `"$extractDir\`""
        }
        '7z' {
            # x = extract with paths, -y = assume yes, -o = output directory
            "x -y -o`"$extractDir`" `"$archivePath`""
        }
    }

    # Execute extraction
    $processInfo = New-Object System.Diagnostics.ProcessStartInfo
    $processInfo.FileName = $toolPath
    $processInfo.Arguments = $arguments
    $processInfo.RedirectStandardOutput = $true
    $processInfo.RedirectStandardError = $true
    $processInfo.UseShellExecute = $false
    $processInfo.CreateNoWindow = $true
    $processInfo.WorkingDirectory = $archiveDir

    try {
        $process = [System.Diagnostics.Process]::Start($processInfo)
        $stdout = $process.StandardOutput.ReadToEnd()
        $stderr = $process.StandardError.ReadToEnd()
        $process.WaitForExit()

        $exitCode = $process.ExitCode
        $output = "$stdout`n$stderr"
    }
    catch {
        Write-StatusMessage -FilePath $archivePath `
            -Message "Archive may be corrupted, handle manually" `
            -Severity 'Error' `
            -SyncHash $SyncHash

        Write-ThreadSafeLog -LogPath $LogPath `
            -FilePath $archivePath `
            -Message "Archive may be corrupted, handle manually - Process error: $_" `
            -Severity 'Error'

        # Cleanup empty directory
        Remove-EmptyDirectory -Path $extractDir

        return @{ Success = $false; Reason = 'Corrupted' }
    }

    # Analyze result
    $errorType = Get-ExtractionErrorType -Output $output -ExitCode $exitCode -Tool $toolType

    $result = switch ($errorType) {
        'Success' {
            Write-StatusMessage -FilePath $archivePath `
                -Message "Extracted successfully" `
                -Severity 'Success' `
                -SyncHash $SyncHash

            @{ Success = $true; Reason = 'Success' }
        }
        'Password' {
            Write-StatusMessage -FilePath $archivePath `
                -Message "Passworded archives will be manually handled by user, skipping..." `
                -Severity 'Warning' `
                -SyncHash $SyncHash

            Write-ThreadSafeLog -LogPath $LogPath `
                -FilePath $archivePath `
                -Message "Passworded archives will be manually handled by user, skipping..." `
                -Severity 'Warning'

            @{ Success = $false; Reason = 'Password' }
        }
        'Corrupted' {
            Write-StatusMessage -FilePath $archivePath `
                -Message "Archive may be corrupted, handle manually" `
                -Severity 'Error' `
                -SyncHash $SyncHash

            Write-ThreadSafeLog -LogPath $LogPath `
                -FilePath $archivePath `
                -Message "Archive may be corrupted, handle manually" `
                -Severity 'Error'

            @{ Success = $false; Reason = 'Corrupted' }
        }
        'DiskSpace' {
            Write-StatusMessage -FilePath $archivePath `
                -Message "You are out of disk space, handle it" `
                -Severity 'Error' `
                -SyncHash $SyncHash

            Write-ThreadSafeLog -LogPath $LogPath `
                -FilePath $archivePath `
                -Message "You are out of disk space, handle it" `
                -Severity 'Error'

            @{ Success = $false; Reason = 'DiskSpace' }
        }
        'MissingFile' {
            Write-StatusMessage -FilePath $archivePath `
                -Message "You may be missing an archive file, handle manually" `
                -Severity 'Error' `
                -SyncHash $SyncHash

            Write-ThreadSafeLog -LogPath $LogPath `
                -FilePath $archivePath `
                -Message "You may be missing an archive file, handle manually" `
                -Severity 'Error'

            @{ Success = $false; Reason = 'MissingFile' }
        }
        'AlreadyExists' {
            Write-StatusMessage -FilePath $archivePath `
                -Message "Extracted file(s) already exist, skipping..." `
                -Severity 'Warning' `
                -SyncHash $SyncHash

            Write-ThreadSafeLog -LogPath $LogPath `
                -FilePath $archivePath `
                -Message "Extracted file(s) already exist, skipping..." `
                -Severity 'Warning'

            @{ Success = $false; Reason = 'AlreadyExists' }
        }
        default {
            # GenericError
            $codeInfo = Get-ExitCodeDescription -ExitCode $exitCode -Tool $toolType

            Write-StatusMessage -FilePath $archivePath `
                -Message "Extraction failed: $($codeInfo.Message)" `
                -Severity 'Error' `
                -SyncHash $SyncHash

            Write-ThreadSafeLog -LogPath $LogPath `
                -FilePath $archivePath `
                -Message "Extraction failed: Exit code $exitCode - $($codeInfo.Message)" `
                -Severity 'Error'

            @{ Success = $false; Reason = 'GenericError' }
        }
    }

    # Cleanup empty directory on failure
    if (-not $result.Success) {
        Remove-EmptyDirectory -Path $extractDir
    }

    return $result
}

function Remove-EmptyDirectory {
    <#
    .SYNOPSIS
        Removes a directory if it's empty.
    .PARAMETER Path
        Path to the directory.
    #>
    param (
        [Parameter(Mandatory)]
        [string]$Path
    )

    if (Test-Path $Path) {
        $items = Get-ChildItem $Path -Recurse -ErrorAction SilentlyContinue
        if ($items.Count -eq 0) {
            Remove-Item $Path -Force -ErrorAction SilentlyContinue
        }
    }
}

function Remove-ArchiveFiles {
    <#
    .SYNOPSIS
        Removes archive file(s) after successful extraction.
    .DESCRIPTION
        For multi-part archives, removes all parts.
    .PARAMETER ArchiveInfo
        PSCustomObject with FullPath and MultiPartInfo.
    #>
    param (
        [Parameter(Mandatory)]
        [PSCustomObject]$ArchiveInfo
    )

    $archivePath = $ArchiveInfo.FullPath
    $directory = [System.IO.Path]::GetDirectoryName($archivePath)

    if ($ArchiveInfo.MultiPartInfo.IsMultiPart) {
        $baseName = $ArchiveInfo.MultiPartInfo.BaseName
        $patternType = $ArchiveInfo.MultiPartInfo.PatternType

        # Get all parts based on pattern type
        $partsToDelete = switch ($patternType) {
            'PartN.rar' {
                Get-ChildItem -Path $directory -Filter "$baseName.part*.rar" -File
            }
            'zip.NNN' {
                Get-ChildItem -Path $directory -Filter "$baseName.zip.*" -File | Where-Object { $_.Name -match '\.zip\.\d{3}$' }
            }
            '7z.NNN' {
                Get-ChildItem -Path $directory -Filter "$baseName.7z.*" -File | Where-Object { $_.Name -match '\.7z\.\d{3}$' }
            }
            'RNN' {
                Get-ChildItem -Path $directory -Filter "$baseName.r*" -File | Where-Object { $_.Name -match '\.r\d{2,}$' }
            }
            'rar+RNN' {
                $rarFile = Get-ChildItem -Path $directory -Filter "$baseName.rar" -File
                $rFiles = Get-ChildItem -Path $directory -Filter "$baseName.r*" -File | Where-Object { $_.Name -match '\.r\d{2,}$' }
                @($rarFile) + @($rFiles) | Where-Object { $_ }
            }
            'NNN' {
                Get-ChildItem -Path $directory -Filter "$baseName.*" -File | Where-Object { $_.Name -match '\.\d{3}$' }
            }
            default {
                @()
            }
        }

        foreach ($part in $partsToDelete) {
            Remove-Item -Path $part.FullName -Force -ErrorAction SilentlyContinue
        }
    }
    else {
        # Single archive - just delete the file
        Remove-Item -Path $archivePath -Force -ErrorAction SilentlyContinue
    }
}
