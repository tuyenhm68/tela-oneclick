@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" -RunDemo -SkipTela -SkipFfmpeg %*
set "RC=%ERRORLEVEL%"
echo.
if not "%RC%"=="0" echo Demo exited with code %RC%.
pause
exit /b %RC%
