@echo off
title ReelVault YouTube server
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0start-youtube-server.ps1"
pause
