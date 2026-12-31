@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0run-r49.ps1" %*
exit /b %errorlevel%
