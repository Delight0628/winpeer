@echo off
echo Requesting administrator rights - click Yes on the UAC prompt
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath powershell -Verb RunAs -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File','%~dp003-trust.ps1')"
echo.
echo Finished. Check logs\trust.log for the result.
pause
