@echo off
setlocal
cd /d "%~dp0"
echo.
echo tela-oneclick installer
echo -----------------------
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
set "RC=%ERRORLEVEL%"
echo.
if not "%RC%"=="0" (
  echo Installer failed with exit code %RC%.
  echo See the logs folder for details.
)
pause
exit /b %RC%
