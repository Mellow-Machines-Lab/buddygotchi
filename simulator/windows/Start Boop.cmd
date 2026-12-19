@echo off
setlocal
cd /d "%~dp0"
if not exist "web\boop-sim.wasm" goto missing
if not exist ".venv\Scripts\python.exe" (
  py -3.12 -m venv .venv || goto failed
)
if not exist ".venv\boop-ready" (
  ".venv\Scripts\python.exe" -m pip install --disable-pip-version-check -r requirements.txt || goto failed
  echo ready> ".venv\boop-ready"
)
".venv\Scripts\python.exe" boop.py || goto failed
exit /b 0
:missing
echo Build the Windows kit first. See README.md.
pause
exit /b 1
:failed
echo Could not start Boop. Check Python 3.12, the py launcher, WebView2 and the installation instructions.
pause
exit /b 1
