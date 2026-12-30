@echo off
setlocal
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-VELORA.ps1" %*
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
  echo.
  echo VELORA failed to launch ^(exit code %EXIT_CODE%^). See the message above.
  pause
)
exit /b %EXIT_CODE%
