#Requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Input', 'Dialog', 'Permissions', 'GridInput', 'ArchiveProgress')][string]$Case,
    [Parameter(Mandatory)][string]$AutoHotkey,
    [Parameter(Mandatory)][string]$RuntimeRoot,
    [string]$Editor,
    [switch]$ManualFocus
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'TestWorkspace.ps1')
$runtime = [IO.Path]::GetFullPath($RuntimeRoot)
$work = New-TestWorkspace $runtime 'work'
$savedRuntime = $env:AUTOHOTKEY_RUNTIME_DIR
$savedTemp = $env:TEMP
$savedTmp = $env:TMP
$run = $null
$report = [ordered]@{ Case = $Case; Passed = $false }
try {
    $env:AUTOHOTKEY_RUNTIME_DIR = $work
    $env:TEMP = $work
    $env:TMP = $work
    if ($Case -eq 'Dialog') {
        New-Item -ItemType Directory -Path (Join-Path $work 'input\Folder [ä] $') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $work 'input\Folder [ä] $\test [1].txt'), "Folder data Äß`n", [Text.UTF8Encoding]::new($false))
        Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
    }
    $stdout = Join-Path $runtime 'stdout.log'
    $stderr = Join-Path $runtime 'stderr.log'
    $validation = Start-Process -FilePath $AutoHotkey -ArgumentList @('/ErrorStdOut=UTF-8', '/Validate', ('"' + (Join-Path $PSScriptRoot "$Case.ahk") + '"')) -Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    if ($validation.ExitCode -ne 0 -or ([IO.File]::ReadAllText($stdout) + [IO.File]::ReadAllText($stderr)).Trim()) {
        throw "Interactive compiler check failed.`n$([IO.File]::ReadAllText($stdout))`n$([IO.File]::ReadAllText($stderr))"
    }
    $arguments = @('/ErrorStdOut=UTF-8', ('"' + (Join-Path $PSScriptRoot "$Case.ahk") + '"'), ('"' + $work + '"'))
    if ($Case -eq 'Input') {
        if (!$Editor -or !(Test-Path -LiteralPath $Editor -PathType Leaf)) { throw 'Input testing requires -Editor pointing to Notepad++.' }
        $arguments += ('"' + $Editor + '"')
    }
    if ($Case -eq 'GridInput' -and $ManualFocus) { $arguments += '--manual-focus' }
    $run = Start-Process -FilePath $AutoHotkey -ArgumentList $arguments -PassThru -WindowStyle Hidden -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    if ($Case -eq 'Dialog') {
        $condition = [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $run.Id)
        $deadline = [DateTime]::UtcNow.AddSeconds(15)
        do {
            if ($run.HasExited) { throw 'The dialog process exited before selection.' }
            $dialog = [System.Windows.Automation.AutomationElement]::RootElement.FindFirst([System.Windows.Automation.TreeScope]::Children, $condition)
            $item = $null
            if ($dialog) {
                $name = [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::NameProperty, 'Folder [ä] $')
                $item = $dialog.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $name)
            }
            if (!$item) { Start-Sleep -Milliseconds 100 }
        } until ($item -or [DateTime]::UtcNow -ge $deadline)
        if (!$item) { throw 'The test folder was not exposed by the real file dialog.' }
        $pattern = $item.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern)
        $pattern.Select()
        [IO.File]::WriteAllText((Join-Path $work 'selection.ready'), 'ready', [Text.UTF8Encoding]::new($false))
    }
    if ($Case -eq 'Permissions' -or ($Case -eq 'GridInput' -and $ManualFocus)) {
        # Native consent or requested manual activation remains pending until
        # the user decides. Never force focus or expire a consent dialog.
        $run.WaitForExit()
    } elseif (!$run.WaitForExit(30000)) { throw 'Interactive test did not finish within its bounded test interval.' }
    $report.ExitCode = $run.ExitCode
    $report.Checks = @([IO.File]::ReadAllLines($stdout) | Where-Object { $_ -like 'PASS *' })
    if ($run.ExitCode -ne 0) { throw "$Case test failed.`n$([IO.File]::ReadAllText($stderr))`n$([IO.File]::ReadAllText($stdout))" }
    $report.Passed = $true
    $report.Checks
} finally {
    if ($run -and !$run.HasExited) {
        $null = $run.CloseMainWindow()
        if (!$run.WaitForExit(3000)) { Stop-Process -Id $run.Id -ErrorAction Stop; $run.WaitForExit() }
    }
    $editorPidPath = Join-Path $work 'editor.pid'
    if ($Case -eq 'Input' -and (Test-Path -LiteralPath $editorPidPath)) {
        $fixtureEditorPid = [int]([IO.File]::ReadAllText($editorPidPath))
        $fixtureEditor = Get-Process -Id $fixtureEditorPid -ErrorAction SilentlyContinue
        if ($fixtureEditor) {
            $details = Get-CimInstance Win32_Process -Filter "ProcessId=$fixtureEditorPid"
            if (!$details.CommandLine.Contains((Join-Path $work 'editor-profile'))) { throw 'Unexpected remaining editor process; refusing cleanup.' }
            Stop-Process -Id $fixtureEditorPid -ErrorAction Stop
            $fixtureEditor.WaitForExit()
        }
    }
    $env:AUTOHOTKEY_RUNTIME_DIR = $savedRuntime
    $env:TEMP = $savedTemp
    $env:TMP = $savedTmp
    Remove-TestWorkspace $runtime 'work'
    $report.CleanupVerified = !(Test-Path -LiteralPath $work)
    [IO.File]::WriteAllText((Join-Path $runtime 'verification.json'), ($report | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))
}
