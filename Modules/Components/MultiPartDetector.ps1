# MultiPartDetector.ps1 - Multi-part archive pattern detection
# Identifies first parts and validates completeness

function Get-MultiPartInfo {
    <#
    .SYNOPSIS
        Analyzes a file path to determine if it's part of a multi-part archive.
    .DESCRIPTION
        Checks various multi-part naming patterns and returns information about
        the archive including whether it's the first part.
    .PARAMETER FilePath
        Full path to the archive file.
    .OUTPUTS
        PSCustomObject with IsMultiPart, IsFirstPart, PartNumber, BaseName, PatternType, Directory, NextPartPath
    #>
    param (
        [Parameter(Mandatory)]
        [string]$FilePath
    )

    $fileName = [System.IO.Path]::GetFileName($FilePath)
    $directory = [System.IO.Path]::GetDirectoryName($FilePath)

    # Pattern definitions with regex and expected "next part" patterns
    # Order matters - more specific patterns first
    $patterns = @(
        # .part1.rar, .part2.rar, etc.
        @{
            Regex           = '\.part(\d+)\.rar$'
            FirstPartNumber = 1
            Type            = 'PartN.rar'
            GetNextPart     = {
                param($baseName, $partNum, $dir)
                Join-Path $dir "$baseName.part$($partNum + 1).rar"
            }
            GetBaseName     = {
                param($fileName)
                $fileName -replace '\.part\d+\.rar$', ''
            }
        },
        # .zip.001, .zip.002, etc.
        @{
            Regex           = '\.zip\.(\d{3})$'
            FirstPartNumber = 1
            Type            = 'zip.NNN'
            GetNextPart     = {
                param($baseName, $partNum, $dir)
                Join-Path $dir "$baseName.zip.$($partNum.ToString('D3'))"
            }
            GetBaseName     = {
                param($fileName)
                $fileName -replace '\.zip\.\d{3}$', ''
            }
        },
        # .7z.001, .7z.002, etc.
        @{
            Regex           = '\.7z\.(\d{3})$'
            FirstPartNumber = 1
            Type            = '7z.NNN'
            GetNextPart     = {
                param($baseName, $partNum, $dir)
                Join-Path $dir "$baseName.7z.$($partNum.ToString('D3'))"
            }
            GetBaseName     = {
                param($fileName)
                $fileName -replace '\.7z\.\d{3}$', ''
            }
        },
        # .r00, .r01, .r02, etc. (continuation of .rar)
        @{
            Regex           = '\.r(\d{2,})$'
            FirstPartNumber = 0
            Type            = 'RNN'
            GetNextPart     = {
                param($baseName, $partNum, $dir)
                $nextNum = $partNum + 1
                Join-Path $dir "$baseName.r$($nextNum.ToString('D2'))"
            }
            GetBaseName     = {
                param($fileName)
                $fileName -replace '\.r\d{2,}$', ''
            }
        },
        # .001, .002, .003 (generic split files)
        @{
            Regex           = '\.(\d{3})$'
            FirstPartNumber = 1
            Type            = 'NNN'
            GetNextPart     = {
                param($baseName, $partNum, $dir)
                $nextNum = $partNum + 1
                Join-Path $dir "$baseName.$($nextNum.ToString('D3'))"
            }
            GetBaseName     = {
                param($fileName)
                $fileName -replace '\.\d{3}$', ''
            }
        }
    )

    foreach ($pattern in $patterns) {
        if ($fileName -match $pattern.Regex) {
            $partNumber = [int]$Matches[1]
            $baseName = & $pattern.GetBaseName $fileName
            $nextPartNum = if ($pattern.Type -eq 'RNN') { $partNumber + 1 } else { $partNumber + 1 }

            return [PSCustomObject]@{
                IsMultiPart  = $true
                IsFirstPart  = ($partNumber -eq $pattern.FirstPartNumber)
                PartNumber   = $partNumber
                BaseName     = $baseName
                PatternType  = $pattern.Type
                Directory    = $directory
                NextPartPath = & $pattern.GetNextPart $baseName $partNumber $directory
            }
        }
    }

    # Check for .rar with .r00/.r01 companions (old-style split where .rar is first)
    if ($fileName -match '\.rar$') {
        $baseName = $fileName -replace '\.rar$', ''
        $r00Path = Join-Path $directory "$baseName.r00"
        $r01Path = Join-Path $directory "$baseName.r01"

        if ((Test-Path $r00Path) -or (Test-Path $r01Path)) {
            return [PSCustomObject]@{
                IsMultiPart  = $true
                IsFirstPart  = $true  # .rar is first in r00/r01 series
                PartNumber   = 0
                BaseName     = $baseName
                PatternType  = 'rar+RNN'
                Directory    = $directory
                NextPartPath = if (Test-Path $r00Path) { $r00Path } else { $r01Path }
            }
        }
    }

    # Not a multi-part archive - determine base name from extension
    $baseName = [System.IO.Path]::GetFileNameWithoutExtension($FilePath)

    return [PSCustomObject]@{
        IsMultiPart  = $false
        IsFirstPart  = $true
        PartNumber   = $null
        BaseName     = $baseName
        PatternType  = 'Single'
        Directory    = $directory
        NextPartPath = $null
    }
}

function Test-MultiPartComplete {
    <#
    .SYNOPSIS
        Checks if a multi-part archive has at least its second part present.
    .DESCRIPTION
        For first parts, validates that the next part exists.
        Single archives always return true.
    .PARAMETER MultiPartInfo
        The PSCustomObject returned by Get-MultiPartInfo.
    .OUTPUTS
        Boolean indicating if the archive is complete (or single).
    #>
    param (
        [Parameter(Mandatory)]
        [PSCustomObject]$MultiPartInfo
    )

    # Single archives are always "complete"
    if (-not $MultiPartInfo.IsMultiPart) {
        return $true
    }

    # Non-first parts shouldn't be processed (they're not in queue)
    if (-not $MultiPartInfo.IsFirstPart) {
        return $true
    }

    # For first parts, check if next part exists
    if ($MultiPartInfo.NextPartPath -and -not (Test-Path $MultiPartInfo.NextPartPath)) {
        return $false
    }

    return $true
}

function Get-MultiPartBaseName {
    <#
    .SYNOPSIS
        Gets the base name for extraction folder creation.
    .DESCRIPTION
        Strips all multi-part suffixes to get clean folder name.
    .PARAMETER FilePath
        Full path to the archive file.
    .OUTPUTS
        String with the base name for folder creation.
    #>
    param (
        [Parameter(Mandatory)]
        [string]$FilePath
    )

    $info = Get-MultiPartInfo -FilePath $FilePath
    return $info.BaseName
}
