@echo off
setlocal
set "PSModulePath=%SystemRoot%\System32\WindowsPowerShell\v1.0\Modules"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Installer.ps1" %*
set "installerExit=%ERRORLEVEL%"
if "%installerExit%" neq "0" pause
exit /b %installerExit%
