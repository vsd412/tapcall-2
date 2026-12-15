@echo off
setlocal
cd /d "%~dp0"
set "PYTHONUTF8=1"
set "work=%LOCALAPPDATA%\TapCall Review"
set "python=%work%\env\Scripts\python.exe"
if exist "%python%" goto install
py -3.13 -c "import platform, sys; sys.exit(platform.machine() != 'AMD64')" || goto python_needed
py -3.13 -m venv "%work%\env" || goto failed
:install
"%python%" -m pip install --disable-pip-version-check -r review-requirements.txt || goto failed
"%python%" -m pip check || goto failed
"%python%" -B viewer\install_library.py --home "%work%" || goto failed
echo Ready. Open Start.cmd to play.
pause
exit /b 0
:python_needed
echo Install Python 3.13 x64 with the py launcher.
:failed
echo Setup stopped. Review the message above and run Setup.cmd again.
pause
exit /b 1
