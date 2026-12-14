@echo off
setlocal
cd /d "%~dp0"
set "GODOT=%~dp0runtime\Godot.exe"
if exist "%GODOT%" goto godot_found
if defined GODOT4 if exist "%GODOT4%" (
  set "GODOT=%GODOT4%"
  goto godot_found
)
if exist "%~dp0..\campus-game\runtime\Godot.exe" (
  set "GODOT=%~dp0..\campus-game\runtime\Godot.exe"
  goto godot_found
)
where godot.exe >nul 2>nul
if not errorlevel 1 (
  set "GODOT=godot.exe"
  goto godot_found
)
echo Godot 4.3 was not found. Install Godot 4.3 or set GODOT4 to its executable path.
pause
exit /b 1
:godot_found
start "ENSA Auditorium editor" "%GODOT%" --editor --path "%~dp0."
exit /b 0
