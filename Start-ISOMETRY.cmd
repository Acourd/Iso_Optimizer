@echo off
setlocal

set "ROOT=%~dp0"
set "SCRIPT=%ROOT%IsometryProtocol.ps1"

if not exist "%SCRIPT%" (
    echo ISOMETRY Protocol source file was not found.
    echo Expected: "%SCRIPT%"
    echo.
    pause
    exit /b 1
)

:: Launch detached and hide the CMD console immediately
start "" powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%SCRIPT%"
exit /b 0
