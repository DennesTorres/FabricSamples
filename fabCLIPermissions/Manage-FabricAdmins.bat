@echo off
REM Run PowerShell in cmd.exe so Fabric CLI works correctly
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0Manage-FabricAdmins.ps1" %*
exit /b %errorlevel%
