@echo off
setlocal
cd /d "%~dp0"
set "PYTHONUTF8=1"
set "work=%LOCALAPPDATA%\TapCall Review"
set "python=%work%\env\Scripts\python.exe"
if not exist "%python%" goto missing
if not exist "%work%\yolov8n-pose.pt" goto missing
"%python%" -B viewer\review_app.py --home "%work%"
if errorlevel 1 pause
exit /b
:missing
echo Run Setup.cmd before playback.
pause
exit /b 1
