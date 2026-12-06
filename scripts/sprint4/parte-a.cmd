@echo off
rem Abre uma janela classica do PowerShell (conhost) para os prints saírem da propria janela.
start "ICEIBank Sprint 4" conhost.exe powershell -NoProfile -ExecutionPolicy Bypass -NoExit -File "%~dp0parte-a.ps1"
