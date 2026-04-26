@echo off
setlocal
title Run Xbox Gaming Services Root Fix

set "SCRIPT=%~dp0Xbox-GamingServices-RootFix.ps1"

if not exist "%SCRIPT%" (
    echo Missing PowerShell script:
    echo "%SCRIPT%"
    pause
    exit /b 1
)

net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Requesting administrator permissions...
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

echo Running Xbox/Gaming Services Root Fix as Administrator...
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%"

echo.
pause
