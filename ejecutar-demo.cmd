@echo off
rem Corre toda la demostración y guarda las capturas en evidencias\capturas
start "Taller Argo Rollouts" conhost.exe powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\04-demo-automatica.ps1"
