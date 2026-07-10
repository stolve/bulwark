@echo off
rem Launches two game windows on this PC: one hosting, one auto-joining localhost.
cd /d "%~dp0"
start "" "engine\Godot_v4.7-stable_win64.exe" --path . --resolution 1100x640 -- --host
timeout /t 3 >nul
start "" "engine\Godot_v4.7-stable_win64.exe" --path . --resolution 1100x640 -- --join
