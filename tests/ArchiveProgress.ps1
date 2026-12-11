#Requires -Version 7.0
[CmdletBinding()]
param([Parameter(Mandatory)][string]$RuntimeRoot)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'TestWorkspace.ps1')
$runtime = [IO.Path]::GetFullPath($RuntimeRoot)
$script = Join-Path (Split-Path -Parent $PSScriptRoot) 'lib\Archive.ps1'
function Invoke-ArchiveFixture([string]$Operation, [string]$InputsPath, [string]$Destination) {
    $pipeline = [System.Management.Automation.PowerShell]::Create()
    try {
        $null = $pipeline.AddCommand($script).AddParameter('Operation', $Operation).AddParameter('InputsPath', $InputsPath).AddParameter('Destination', $Destination)
        $invocationFailed = $false
        try { $null = $pipeline.Invoke() } catch { $invocationFailed = $true }
        [pscustomobject]@{ Success = !$invocationFailed -and !$pipeline.HadErrors; Progress = @($pipeline.Streams.Progress) }
    } finally { $pipeline.Dispose() }
}
function Assert-ArchiveProgress($Condition, [string]$Message) {
    if (!$Condition) { throw $Message }
    Write-Output ('PASS ' + $Message)
}
$work = New-TestWorkspace $runtime 'zip-progress'
try {
    $inputDirectory = Join-Path $work 'input [ä] $'
    New-Item -ItemType Directory -Path $inputDirectory -Force | Out-Null
    foreach ($number in 1..8) {
        [IO.File]::WriteAllText((Join-Path $inputDirectory ("file [$number].txt")), (("Content Äß $number`n") * 3000), [Text.UTF8Encoding]::new($false))
    }
    $list = Join-Path $work 'inputs.txt'
    $archive = Join-Path $work 'output [ä] $.zip'
    $expanded = Join-Path $work 'expanded'
    [IO.File]::WriteAllText($list, $inputDirectory + "`n", [Text.UTF8Encoding]::new($false))
    $compressed = Invoke-ArchiveFixture 'Compress' $list $archive
    $compressionPercentages = @($compressed.Progress | Where-Object { $_.Activity -eq 'Compress-Archive' -and $_.RecordType -eq 'Processing' -and $_.PercentComplete -gt 0 -and $_.PercentComplete -lt 100 })
    Assert-ArchiveProgress ($compressed.Success -and $compressionPercentages.Count -gt 0) 'ZIP creation emits actual intermediate native progress percentages'
    Assert-ArchiveProgress (@($compressed.Progress | Where-Object { $_.Activity -eq 'Creating ZIP archive' -and $_.RecordType -eq 'Completed' }).Count -gt 0) 'ZIP creation clears its stage progress after completion'
    [IO.File]::WriteAllText($list, $archive + "`n", [Text.UTF8Encoding]::new($false))
    $extracted = Invoke-ArchiveFixture 'Expand' $list $expanded
    $extractionPercentages = @($extracted.Progress | Where-Object { $_.Activity -eq 'Expand-Archive' -and $_.RecordType -eq 'Processing' -and $_.PercentComplete -gt 0 -and $_.PercentComplete -lt 100 })
    Assert-ArchiveProgress ($extracted.Success -and $extractionPercentages.Count -gt 0) 'ZIP extraction emits actual intermediate native progress percentages'
    Assert-ArchiveProgress (@($extracted.Progress | Where-Object { $_.Activity -eq 'Extracting ZIP archive' -and $_.RecordType -eq 'Completed' }).Count -gt 0) 'ZIP extraction clears its stage progress after completion'
    foreach ($file in Get-ChildItem -LiteralPath $inputDirectory -File) {
        $copy = Join-Path $expanded $file.Name
        Assert-ArchiveProgress ((Test-Path -LiteralPath $copy -PathType Leaf) -and
            (Get-FileHash -LiteralPath $file.FullName).Hash -eq (Get-FileHash -LiteralPath $copy).Hash) ('A single folder puts ' + $file.Name + ' at the ZIP root')
    }
    Assert-ArchiveProgress (!(Test-Path -LiteralPath (Join-Path $expanded 'input [ä] $'))) 'A single folder does not add its own name as a ZIP directory'

    $secondDirectory = Join-Path $work 'second folder'
    $null = New-Item -ItemType Directory -Path $secondDirectory
    $secondFile = Join-Path $secondDirectory 'second.txt'
    $standaloneFile = Join-Path $work 'standalone.txt'
    [IO.File]::WriteAllText($secondFile, 'Second')
    [IO.File]::WriteAllText($standaloneFile, 'Standalone')
    $multipleArchive = Join-Path $work 'multiple.zip'
    $multipleExpanded = Join-Path $work 'multiple'
    [IO.File]::WriteAllLines($list, @($inputDirectory, $secondDirectory, $standaloneFile))
    $multiple = Invoke-ArchiveFixture 'Compress' $list $multipleArchive
    [IO.File]::WriteAllLines($list, @($multipleArchive))
    $extractedMultiple = Invoke-ArchiveFixture 'Expand' $list $multipleExpanded
    Assert-ArchiveProgress ($multiple.Success -and $extractedMultiple.Success -and
        (Test-Path -LiteralPath (Join-Path $multipleExpanded 'input [ä] $\file [1].txt') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $multipleExpanded 'second folder\second.txt') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $multipleExpanded 'standalone.txt') -PathType Leaf)) 'Multiple selected items retain their top-level names'

    $emptyDirectory = Join-Path $work 'empty folder'
    $emptyArchive = Join-Path $work 'empty.zip'
    $null = New-Item -ItemType Directory -Path $emptyDirectory
    [IO.File]::WriteAllLines($list, @($emptyDirectory))
    $empty = Invoke-ArchiveFixture 'Compress' $list $emptyArchive
    Assert-ArchiveProgress $empty.Success 'A single empty folder creates a valid ZIP'
    $emptyZip = [IO.Compression.ZipFile]::OpenRead($emptyArchive)
    try { Assert-ArchiveProgress ($emptyZip.Entries.Count -eq 0) 'The empty ZIP contains no wrapper folder' } finally { $emptyZip.Dispose() }

    [IO.File]::WriteAllText($list, (Join-Path $work 'missing.txt') + "`n", [Text.UTF8Encoding]::new($false))
    $failed = Invoke-ArchiveFixture 'Compress' $list $archive
    Assert-ArchiveProgress (!$failed.Success -and @($failed.Progress | Where-Object { $_.Activity -eq 'Creating ZIP archive' -and $_.RecordType -eq 'Completed' }).Count -gt 0) 'A failed ZIP operation reports failure and clears its stage progress'
    Write-Output ('MEASURE Native ZIP progress: compression=' + $compressionPercentages.Count + ', extraction=' + $extractionPercentages.Count)
} finally {
    Remove-TestWorkspace $runtime 'zip-progress'
}
