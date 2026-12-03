@echo off
echo Requesting administrator rights - click Yes on the UAC prompt
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath powershell -Verb RunAs -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File','d:\Trae\e500-link\scripts\set-trust.ps1')"
echo.
echo Finished. You can close this window.
pause
