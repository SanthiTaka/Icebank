@echo off
start "ICEIBank Sprint 4" conhost.exe powershell -NoProfile -ExecutionPolicy Bypass -NoExit -File "%~dp0parte-f.ps1" -SemFalhas
