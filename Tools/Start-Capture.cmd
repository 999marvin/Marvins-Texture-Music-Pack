@echo off
setlocal
set "PSModulePath=%SystemRoot%\System32\WindowsPowerShell\v1.0\Modules"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0Capture-RetroRewind-State.ps1" %*
set "captureExit=%ERRORLEVEL%"
if "%captureExit%" neq "0" pause
exit /b %captureExit%
