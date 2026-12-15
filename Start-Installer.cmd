@echo off
setlocal
set "PSModulePath=%SystemRoot%\System32\WindowsPowerShell\v1.0\Modules"
set "packShell=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if "%~1"=="" (
    if exist "%SystemRoot%\System32\conhost.exe" (
        start "Marvin's Texture and Music Pack" "%SystemRoot%\System32\conhost.exe" "%packShell%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0Installer.ps1" -Action Menu
    ) else (
        start "Marvin's Texture and Music Pack" "%packShell%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0Installer.ps1" -Action Menu
    )
    exit /b
)
"%packShell%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0Installer.ps1" %*
set "installerExit=%ERRORLEVEL%"
exit /b %installerExit%
