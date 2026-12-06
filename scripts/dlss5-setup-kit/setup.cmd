@echo off
rem chiaki-ng DLSS 5: setup kit for NVIDIA RTX and AMD Radeon (NeuralHub) cards. Double-click to run.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup-dlss5.ps1" %*
echo.
pause
