@echo off
cd /d "%~dp0"
if not exist "engine\Godot_v4.7-stable_win64.exe" (
    echo Engine not found - run "Setup.bat" first.
    pause
    exit /b 1
)
if not exist ".godot\imported" (
    echo First run: importing assets, one moment...
    "engine\Godot_v4.7-stable_win64.exe" --headless --path . --import
)
start "" "engine\Godot_v4.7-stable_win64.exe" --path .
