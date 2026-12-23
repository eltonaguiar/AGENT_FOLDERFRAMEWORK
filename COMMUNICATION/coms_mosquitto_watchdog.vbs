' coms_mosquitto_watchdog.vbs — launch the mosquitto watchdog with NO visible console.
Option Explicit
Dim sh, cmd
cmd = "powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden " & _
      "-File ""C:\Users\zerou\repos\AGENT_FOLDERFRAMEWORK\COMMUNICATION\coms_mosquitto_watchdog.ps1"""
Set sh = CreateObject("WScript.Shell")
sh.Run cmd, 0, False
