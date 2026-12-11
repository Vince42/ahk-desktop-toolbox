#Requires -Version 7.0
[CmdletBinding()]
param([Parameter(Mandatory)][string]$RuntimeRoot)
$ErrorActionPreference = 'Stop'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (!$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'The fixture requires the approved one-time elevation.' }
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class AutoHotkeyConsoleFixture {
    [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hwnd, int command);
}
'@
$host.UI.RawUI.WindowTitle = 'AutoHotkey elevated PowerShell regression fixture'
$window = [AutoHotkeyConsoleFixture]::GetConsoleWindow()
[uint32]$windowProcess = 0
$null = [AutoHotkeyConsoleFixture]::GetWindowThreadProcessId($window, [ref]$windowProcess)
$null = [AutoHotkeyConsoleFixture]::ShowWindow($window, 3)
[Console]::WriteLine('Temporary PowerShell 7 window for the AutoHotkey permission regression test.')
try {
    [IO.File]::WriteAllText((Join-Path $RuntimeRoot 'fixture.ready'), "$($window.ToInt64())`n$windowProcess`n$PID`n$($PSVersionTable.PSVersion)", [Text.UTF8Encoding]::new($false))
    while (!(Test-Path -LiteralPath (Join-Path $RuntimeRoot 'fixture.close'))) { Start-Sleep -Milliseconds 100 }
} finally {
    [IO.File]::WriteAllText((Join-Path $RuntimeRoot 'fixture.exited'), 'exited', [Text.UTF8Encoding]::new($false))
}
