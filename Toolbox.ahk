#Requires AutoHotkey v2.0
#SingleInstance Force

SetWorkingDir(A_ScriptDir)

#Include lib\App.ahk
#Include lib\modules\Explorer.ahk
#Include lib\modules\WindowManager.ahk
#Include lib\modules\ArchiveManager.ahk
#Include lib\modules\Macro.ahk

if !A_IsAdmin && App.setting.admin_run_check {
    reminder := 'Some window and file operations can request administrator rights when needed.'
        . Chr(10) Chr(10) 'Keep the startup reminder about administrator permissions?'
    if MsgBox(reminder, 'Administrator permissions', 'YesNo Iconi') = 'No'
        App.setting.admin_run_check := 0
}

ExplorerTabs.start()
InstallKeybdHook()
backtickKey := Format('vk{:02X}', GetKeyVK('``'))
Hotkey('#' backtickKey, (*) => Macro.embedOneStick())
Hotkey('#+' backtickKey, (*) => Macro.embedThreeStick())

; File Explorer and file dialogs
#!R:: Explorer.navigateFolder('shell:recent')
#!L:: Explorer.openFileLocation()
#!^N:: Explorer.createNewTextFile()
#!^L:: Explorer.openLinkDialog(false, 'l')
#!^J:: Explorer.openLinkDialog(true, 'j')
#^N:: Explorer.openDefaultEditor()
#^+N:: Explorer.openFileInDefaultEditor()
#<:: Send('^{NumpadAdd}')

#HotIf Explorer.isWin11 && WinActive('ahk_class CabinetWClass')
^<!t:: ExplorerTabs.open(true)
^+t:: ExplorerTabs.open(false)
#HotIf

; Windows and virtual desktops
^#NumpadAdd:: WindowManager.resizeCycle()
^#NumpadSub:: WindowManager.resizeCycle(0)
^#NumpadDiv:: WindowSizePresets.toggleShortcut()
#NumpadDiv:: WindowManager.swapOrientation()
$#!PgUp:: WindowManager.openSnapLayouts()
^#+Left:: WindowManager.moveToNeighbourDesktop(0)
^#+Right:: WindowManager.moveToNeighbourDesktop()

; Archives. The hook lets the forwarded Snap layouts shortcut reach Windows.
$#Z:: {
    App.setting.search_all_explorers := 0
    ArchiveManager.zip()
}
#+Z:: {
    App.setting.search_all_explorers := 0
    ArchiveManager.unzip()
}
#^Z:: {
    App.setting.search_all_explorers := 1
    ArchiveManager.zip()
}
#^+Z:: {
    App.setting.search_all_explorers := 1
    ArchiveManager.unzip()
}

; Text editing. The backtick shortcuts use the active keyboard layout.
$#CapsLock:: Macro.rotateCase()

; Shells and system controls
#^C:: Explorer.runCMD()
#^+C:: Explorer.runCMD(1)
#^P:: Explorer.runPowerShell()
#^+P:: Explorer.runPowerShell(1)
^!#Home:: Run('shutdown /r /f /t 0')
^!#End:: Run('shutdown /s /f /t 0')
^!#PgDn:: Run('shutdown /h')

; Settings and diagnostics
#ScrollLock:: App.settingGui.openShortcut()
#F1:: App.commandsGui.toggle()

; Personal folder, application and SSH key bindings.
#Include "*i Toolbox.local.ahk"
