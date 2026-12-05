@echo off
rem No arguments: open the window without a console (conhost --headless). With arguments (-List etc.): output to this console.
if "%~1"=="" (
    start "" conhost.exe --headless powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0LMTweaker.ps1"
) else (
    powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0LMTweaker.ps1" %*
)
