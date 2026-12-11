#Requires -Version 7.0

function Get-TestWorkspacePath([string]$RuntimeRoot, [string]$Name) {
    $root = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($RuntimeRoot))
    $work = [IO.Path]::GetFullPath((Join-Path $root $Name))
    if ([IO.Path]::GetDirectoryName($work) -ne $root) { throw 'The fixture must be a direct child of its runtime root.' }
    for ($directory = [IO.DirectoryInfo]::new($root); $directory; $directory = $directory.Parent) {
        if ($directory.Exists -and ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'The test runtime path contains a reparse point.'
        }
    }
    $work
}

function New-TestWorkspace([string]$RuntimeRoot, [string]$Name) {
    $work = Get-TestWorkspacePath $RuntimeRoot $Name
    $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($work))
    $null = New-Item -ItemType Directory -Path $work -ErrorAction Stop
    try {
        [IO.File]::WriteAllText((Join-Path $work '.ahk-desktop-toolbox-fixture'), $Name)
    } catch {
        [IO.Directory]::Delete($work)
        throw
    }
    $work
}

function Remove-TestWorkspace([string]$RuntimeRoot, [string]$Name) {
    $work = Get-TestWorkspacePath $RuntimeRoot $Name
    $entry = Get-Item -LiteralPath $work -Force -ErrorAction SilentlyContinue
    if (!$entry) { return }
    if (!$entry.PSIsContainer -or ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'The test fixture must be a regular directory.'
    }
    $links = @(Get-ChildItem -LiteralPath $work -Recurse -Force | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint })
    if ($links.Count) { throw 'Unexpected reparse point in test fixtures.' }
    $marker = Join-Path $work '.ahk-desktop-toolbox-fixture'
    if (!(Test-Path -LiteralPath $marker -PathType Leaf) -or [IO.File]::ReadAllText($marker) -cne $Name) {
        throw 'The directory is missing the test runner ownership marker.'
    }
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction Stop
    if (Test-Path -LiteralPath $work) { throw 'Test fixture cleanup failed.' }
}
