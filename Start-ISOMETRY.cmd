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

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%"
set "EXITCODE=%ERRORLEVEL%"

if not "%EXITCODE%"=="0" (
    echo.
    echo ISOMETRY Protocol closed with exit code %EXITCODE%.
    pause
)

exit /b %EXITCODE%
