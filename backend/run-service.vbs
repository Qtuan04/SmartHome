Option Explicit

Dim shell, fileSystem, serviceScript, command
Set shell = CreateObject("WScript.Shell")
Set fileSystem = CreateObject("Scripting.FileSystemObject")
serviceScript = fileSystem.BuildPath(fileSystem.GetParentFolderName(WScript.ScriptFullName), "run-service.ps1")
command = """" & shell.ExpandEnvironmentStrings("%SystemRoot%") & "\System32\WindowsPowerShell\v1.0\powershell.exe"" " & _
    "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File """ & serviceScript & """"
WScript.Quit shell.Run(command, 0, True)
