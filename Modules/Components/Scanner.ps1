# Scanner.ps1 - Directory scanning for archive files
# Finds archives and filters based on multi-part rules

function Get-ArchiveFiles {
    <#
    .SYNOPSIS
        Scans a directory for archive files.
    .DESCRIPTION
        Finds .rar, .zip, .7z, and split archives.
        Filters out non-first parts of multi-part archives.
        Returns info about archives ready for extraction queue.
    .PARAMETER Path
        Root directory to scan.
    .PARAMETER Recurse
        Include subdirectories in scan.
    .PARAMETER LogPath
        Path to error.log for logging missing parts.
    .PARAMETER SyncHash
        Synchronized hashtable for thread-safe console output.
    .OUTPUTS
        Array of PSCustomObjects with FullPath, FileName, Extension, Size, MultiPartInfo
    #>
    param (
        [Parameter(Mandatory)]
        [string]$Path,

        [switch]$Recurse,

        [Parameter(Mandatory)]
        [string]$LogPath,

        [Parameter(Mandatory)]
        [hashtable]$SyncHash
    )

    # Define archive extensions to scan for
    $extensions = @(
        '*.rar',
        '*.zip',
        '*.7z',
        '*.001'      # Split archives (will filter for first parts)
    )

    $archives = [System.Collections.ArrayList]::new()
    $skippedParts = [System.Collections.ArrayList]::new()

    foreach ($ext in $extensions) {
        $files = Get-ChildItem -Path $Path -Filter $ext -File -Recurse:$Recurse -ErrorAction SilentlyContinue

        foreach ($file in $files) {
            $multiPartInfo = Get-MultiPartInfo -FilePath $file.FullName

            # Skip non-first parts of multi-part archives (don't log, just skip)
            if ($multiPartInfo.IsMultiPart -and -not $multiPartInfo.IsFirstPart) {
                [void]$skippedParts.Add($file.FullName)
                continue
            }

            # Check multi-part completeness for first parts
            if ($multiPartInfo.IsMultiPart -and -not (Test-MultiPartComplete -MultiPartInfo $multiPartInfo)) {
                # Log missing part error
                Write-StatusMessage -FilePath $file.FullName `
                    -Message "You may be missing an archive file, handle manually" `
                    -Severity 'Error' `
                    -SyncHash $SyncHash

                Write-ThreadSafeLog -LogPath $LogPath `
                    -FilePath $file.FullName `
                    -Message "You may be missing an archive file, handle manually" `
                    -Severity 'Error'

                continue
            }

            # Skip .r00, .r01, etc. - these are handled via the .rar first part
            if ($file.Extension -match '^\.r\d{2,}$') {
                continue
            }

            [void]$archives.Add([PSCustomObject]@{
                FullPath      = $file.FullName
                FileName      = $file.Name
                Extension     = $file.Extension.ToLower()
                Size          = $file.Length
                MultiPartInfo = $multiPartInfo
            })
        }
    }

    return $archives.ToArray()
}

function Get-ArchiveCount {
    <#
    .SYNOPSIS
        Quick count of archives without full processing.
    .DESCRIPTION
        Returns estimated count for progress display.
    .PARAMETER Path
        Root directory to scan.
    .PARAMETER Recurse
        Include subdirectories.
    .OUTPUTS
        Integer count of archive files.
    #>
    param (
        [Parameter(Mandatory)]
        [string]$Path,

        [switch]$Recurse
    )

    $extensions = @('*.rar', '*.zip', '*.7z', '*.001')
    $count = 0

    foreach ($ext in $extensions) {
        $files = Get-ChildItem -Path $Path -Filter $ext -File -Recurse:$Recurse -ErrorAction SilentlyContinue
        $count += ($files | Measure-Object).Count
    }

    return $count
}
