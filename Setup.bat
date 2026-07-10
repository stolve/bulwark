@echo off
rem One-time setup for fresh clones: downloads the Godot 4.7 engine and
rem imports the game assets. After this, use "Play Bulwark.bat".
cd /d "%~dp0"

if exist "engine\Godot_v4.7-stable_win64.exe" goto import
echo Downloading Godot 4.7 engine (about 55 MB)...
powershell -NoProfile -Command "$ProgressPreference='SilentlyContinue'; Invoke-WebRequest -Uri 'https://github.com/godotengine/godot/releases/download/4.7-stable/Godot_v4.7-stable_win64.exe.zip' -OutFile 'engine.zip'; Expand-Archive engine.zip -DestinationPath engine -Force; Remove-Item engine.zip"
if not exist "engine\Godot_v4.7-stable_win64.exe" (
    echo Download failed - check your internet connection and try again.
    pause
    exit /b 1
)

:import
echo Importing game assets (first run only, ~30s)...
"engine\Godot_v4.7-stable_win64.exe" --headless --path . --import
echo.
echo Setup complete! Double-click "Play Bulwark.bat" to play.
pause
