#Requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Compress', 'Expand')][string]$Operation,
    [Parameter(Mandatory)][string]$InputsPath,
    [Parameter(Mandatory)][string]$Destination,
    [switch]$Update
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'Continue'
if ($PSVersionTable.PSVersion -ge [version]'7.2') {
    $PSStyle.Progress.View = 'Classic'
}
$activity = if ($Operation -eq 'Compress') { 'Creating ZIP archive' } else { 'Extracting ZIP archive' }
if ($Host.Name -eq 'ConsoleHost') {
    $Host.UI.RawUI.WindowTitle = 'AutoHotkey - ' + $activity + ' - ' + [IO.Path]::GetFileName($Destination.TrimEnd([char[]]'\/'))
}
Write-Host $activity
Write-Host ('Destination: ' + $Destination)
$candidate = $null
try {
    Write-Progress -Id 1 -Activity $activity -Status 'Preparing files' -CurrentOperation $Destination
    $inputs = [IO.File]::ReadAllLines($InputsPath, [Text.Encoding]::UTF8)
    if (!$inputs.Count) { throw 'No filesystem items were supplied.' }
    if ($Operation -eq 'Expand') {
        if ($inputs.Count -ne 1) { throw 'Expand requires exactly one archive.' }
        Write-Progress -Id 1 -Activity $activity -Status 'Extracting files' -CurrentOperation $Destination
        Expand-Archive -LiteralPath $inputs[0] -DestinationPath $Destination -Force
        return
    }
    if ($inputs.Count -eq 1 -and (Test-Path -LiteralPath $inputs[0] -PathType Container)) {
        $inputs = @(Get-ChildItem -LiteralPath $inputs[0] | ForEach-Object FullName)
    }
    $candidate = Join-Path ([IO.Path]::GetDirectoryName($InputsPath)) ('archive-' + [guid]::NewGuid().ToString('N') + '.zip')
    $updateExisting = $Update -and (Test-Path -LiteralPath $Destination)
    if ($updateExisting) {
        Write-Progress -Id 1 -Activity $activity -Status 'Copying the existing archive' -CurrentOperation $Destination
        Copy-Item -LiteralPath $Destination -Destination $candidate
    }
    if ($inputs.Count) {
        Write-Progress -Id 1 -Activity $activity -Status 'Compressing files' -CurrentOperation $Destination
        Compress-Archive -LiteralPath $inputs -DestinationPath $candidate -Update:$updateExisting
    } elseif (!$updateExisting) {
        # A selected empty directory still produces a valid ZIP.
        [IO.Compression.ZipFile]::Open($candidate, [IO.Compression.ZipArchiveMode]::Create).Dispose()
    }
    Write-Progress -Id 1 -Activity $activity -Status 'Checking the archive' -CurrentOperation $Destination
    $archive = [IO.Compression.ZipFile]::OpenRead($candidate)
    try { $null = $archive.Entries.Count } finally { $archive.Dispose() }
    Write-Progress -Id 1 -Activity $activity -Status 'Saving the archive' -CurrentOperation $Destination
    Move-Item -LiteralPath $candidate -Destination $Destination -Force
} finally {
    Write-Progress -Id 1 -Activity $activity -Completed
    if ($candidate -and (Test-Path -LiteralPath $candidate)) { Remove-Item -LiteralPath $candidate -ErrorAction Stop }
}
