# ExitCodeMapper.ps1 - Exit code interpretation for unrar and 7z
# Maps exit codes and output patterns to meaningful error types

# unrar exit codes (from WinRAR/unrar documentation)
$script:UnrarExitCodes = @{
    0   = @{ Severity = 'Success';  Message = 'Successful operation' }
    1   = @{ Severity = 'Warning';  Message = 'Non-fatal warning occurred' }
    2   = @{ Severity = 'Error';    Message = 'Fatal error occurred' }
    3   = @{ Severity = 'Error';    Message = 'CRC error - archive may be corrupted' }
    4   = @{ Severity = 'Error';    Message = 'Archive is locked' }
    5   = @{ Severity = 'Error';    Message = 'Write error - possibly disk full' }
    6   = @{ Severity = 'Error';    Message = 'File open error - archive may be missing' }
    7   = @{ Severity = 'Error';    Message = 'User error - wrong command line option' }
    8   = @{ Severity = 'Error';    Message = 'Memory allocation error' }
    9   = @{ Severity = 'Error';    Message = 'File create error - possibly permission denied' }
    10  = @{ Severity = 'Warning';  Message = 'No files matching pattern' }
    11  = @{ Severity = 'Password'; Message = 'Wrong password or encrypted archive' }
    255 = @{ Severity = 'Error';    Message = 'User cancelled operation' }
}

# 7z exit codes
$script:SevenZipExitCodes = @{
    0   = @{ Severity = 'Success';  Message = 'Successful operation' }
    1   = @{ Severity = 'Warning';  Message = 'Non-fatal warning - some files may have been locked' }
    2   = @{ Severity = 'Error';    Message = 'Fatal error occurred' }
    7   = @{ Severity = 'Error';    Message = 'Command line error' }
    8   = @{ Severity = 'Error';    Message = 'Not enough memory' }
    255 = @{ Severity = 'Error';    Message = 'User stopped the process' }
}

# Error patterns to detect from stdout/stderr
$script:ErrorPatterns = @{
    # Password-related patterns
    Password = @(
        'password is incorrect'
        'wrong password'
        'encrypted file'
        'password required'
        'checksum error in the encrypted file'
        'CRC failed in the encrypted file'
        'corrupt file or wrong password'
        'enter password'
        'encrypted archive'
    )

    # Corruption patterns
    Corrupted = @(
        'CRC failed'
        'checksum failed'
        'data error'
        'unexpected end of archive'
        'archive is corrupt'
        'packed data CRC failed'
        'headers error'
        'broken archive'
        'is not RAR archive'
        'is not supported archive'
    )

    # Disk space patterns
    DiskSpace = @(
        'no space left on device'
        'not enough space'
        'disk full'
        'write error'
        'there is not enough space'
        'insufficient disk space'
    )

    # Missing file patterns
    MissingFile = @(
        'cannot find'
        'no such file'
        'file not found'
        'cannot open'
        'is not found'
        'missing volume'
        'next volume is required'
        'insert disk'
    )

    # Files already exist
    AlreadyExists = @(
        'already exists'
        'would overwrite'
        'file exists'
    )
}

function Get-ExtractionErrorType {
    <#
    .SYNOPSIS
        Analyzes extraction output and exit code to determine error type.
    .DESCRIPTION
        Checks exit codes first, then parses output for known error patterns.
    .PARAMETER Output
        Combined stdout and stderr from the extraction tool.
    .PARAMETER ExitCode
        The exit code returned by the extraction tool.
    .PARAMETER Tool
        Either 'unrar' or '7z'.
    .OUTPUTS
        String: 'Success', 'Password', 'Corrupted', 'DiskSpace', 'MissingFile', 'AlreadyExists', or 'GenericError'
    #>
    param (
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Output,

        [Parameter(Mandatory)]
        [int]$ExitCode,

        [Parameter(Mandatory)]
        [ValidateSet('unrar', '7z')]
        [string]$Tool
    )

    # Check exit code first for specific conditions
    if ($Tool -eq 'unrar') {
        switch ($ExitCode) {
            0  { return 'Success' }
            11 { return 'Password' }
            3  { return 'Corrupted' }
            5  { return 'DiskSpace' }
            6  { return 'MissingFile' }
        }
    }
    elseif ($Tool -eq '7z') {
        if ($ExitCode -eq 0) { return 'Success' }
    }

    # If exit code doesn't indicate specific error, parse output
    $outputLower = $Output.ToLower()

    foreach ($errorType in $script:ErrorPatterns.Keys) {
        foreach ($pattern in $script:ErrorPatterns[$errorType]) {
            if ($outputLower -match [regex]::Escape($pattern.ToLower())) {
                return $errorType
            }
        }
    }

    # Generic failure if exit code is non-zero but no pattern matched
    if ($ExitCode -ne 0) {
        return 'GenericError'
    }

    return 'Success'
}

function Get-ExitCodeDescription {
    <#
    .SYNOPSIS
        Gets a human-readable description for an exit code.
    .PARAMETER ExitCode
        The exit code from the tool.
    .PARAMETER Tool
        Either 'unrar' or '7z'.
    .OUTPUTS
        Hashtable with Severity and Message keys.
    #>
    param (
        [Parameter(Mandatory)]
        [int]$ExitCode,

        [Parameter(Mandatory)]
        [ValidateSet('unrar', '7z')]
        [string]$Tool
    )

    $codeMap = if ($Tool -eq 'unrar') { $script:UnrarExitCodes } else { $script:SevenZipExitCodes }

    if ($codeMap.ContainsKey($ExitCode)) {
        return $codeMap[$ExitCode]
    }

    return @{
        Severity = 'Error'
        Message  = "Unknown exit code: $ExitCode"
    }
}
