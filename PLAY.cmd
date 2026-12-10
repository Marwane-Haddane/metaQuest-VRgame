@echo off
setlocal
cd /d "%~dp0"
if not exist "%~dp0runtime\Godot.exe" (
  echo The bundled Godot runtime is missing. Please restore the runtime folder.
  pause
  exit /b 1
)
rem First run on a fresh copy: import the assets once (about a minute), then play.
if not exist "%~dp0.godot\imported" (
  echo Preparing ENSA Auditorium for the first launch...
  "%~dp0runtime\Godot.exe" --headless --path "%~dp0." --import
)
start "ENSA Auditorium" "%~dp0runtime\Godot.exe" --path "%~dp0."
exit /b 0
