#Requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$AutoHotkey,
    [Parameter(Mandatory)][string]$RuntimeRoot,
    [switch]$CleanupOnly
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'TestWorkspace.ps1')
$repo = Split-Path -Parent $PSScriptRoot
$runtime = [IO.Path]::GetFullPath($RuntimeRoot)
if ($CleanupOnly) { Remove-TestWorkspace $runtime 'work'; Write-Output 'Test fixture cleanup verified.'; exit }
$previousRuntime = $env:AUTOHOTKEY_RUNTIME_DIR
$previousTemp = $env:TEMP
$previousTmp = $env:TMP
$stdout = Join-Path $runtime 'stdout.log'
$stderr = Join-Path $runtime 'stderr.log'
$report = [ordered]@{ PowerShell = $PSVersionTable.PSVersion.ToString(); AutoHotkey = (Get-Item -LiteralPath $AutoHotkey).VersionInfo.FileVersion; Passed = $false }
$work = New-TestWorkspace $runtime 'work'
try {
    $env:AUTOHOTKEY_RUNTIME_DIR = $work
    $env:TEMP = $work
    $env:TMP = $work
    $entryPoint = Join-Path $repo 'Toolbox.ahk'
    $testScripts = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.ahk' -File | ForEach-Object FullName)
    foreach ($script in @($entryPoint) + $testScripts) {
        $validation = Start-Process -FilePath $AutoHotkey -ArgumentList @('/ErrorStdOut=UTF-8', '/Validate', ('"' + $script + '"')) -Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput $stdout -RedirectStandardError $stderr
        if ($validation.ExitCode -ne 0) { throw "Validation failed: $script`n$([IO.File]::ReadAllText($stderr))" }
        if (([IO.File]::ReadAllText($stdout) + [IO.File]::ReadAllText($stderr)).Trim()) { throw "Compiler output while validating $script`n$([IO.File]::ReadAllText($stdout))`n$([IO.File]::ReadAllText($stderr))" }
    }
    $report.Checks = @()
    $report.Measurements = @()
    foreach ($case in @('Core', 'SizePresets', 'Grid', 'GridRuntime')) {
        $run = Start-Process -FilePath $AutoHotkey -ArgumentList @('/ErrorStdOut=UTF-8', ('"' + (Join-Path $PSScriptRoot "$case.ahk") + '"'), ('"' + $work + '"')) -Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput $stdout -RedirectStandardError $stderr
        $report.ExitCode = $run.ExitCode
        $report.Checks += @([IO.File]::ReadAllLines($stdout) | Where-Object { $_ -like 'PASS *' })
        $report.Measurements += @([IO.File]::ReadAllLines($stdout) | Where-Object { $_ -like 'MEASURE *' })
        if ($run.ExitCode -ne 0) { throw "$case regression checks failed.`n$([IO.File]::ReadAllText($stderr))`n$([IO.File]::ReadAllText($stdout))" }
    }
    $archiveChecks = @(& (Join-Path $PSScriptRoot 'ArchiveProgress.ps1') -RuntimeRoot $work)
    $report.Checks += @($archiveChecks | Where-Object { $_ -like 'PASS *' })
    $report.Measurements += @($archiveChecks | Where-Object { $_ -like 'MEASURE *' })
    $report.Passed = $true
    $report.Checks
} finally {
    $env:AUTOHOTKEY_RUNTIME_DIR = $previousRuntime
    $env:TEMP = $previousTemp
    $env:TMP = $previousTmp
    Remove-TestWorkspace $runtime 'work'
    $report.CleanupVerified = !(Test-Path -LiteralPath $work)
    [IO.File]::WriteAllText((Join-Path $runtime 'verification.json'), ($report | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))
}
