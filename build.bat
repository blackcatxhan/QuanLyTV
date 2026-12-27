@echo off
rem Build QuanLyTV.exe. Double-click, or "build.bat nopause" from another script.
setlocal
cd /d "%~dp0"

set "PY=py -3"
%PY% -c "import sys; sys.exit(sys.version_info < (3, 10))" >nul 2>&1
if not errorlevel 1 goto have_python
set "PY=python"
%PY% -c "import sys; sys.exit(sys.version_info < (3, 10))" >nul 2>&1
if not errorlevel 1 goto have_python
echo [LOI] Can Python 3.10 tro len. Tai tai https://www.python.org/downloads/ va chon "Add to PATH".
goto failed

:have_python
echo [1/4] Tao moi truong rieng .venv
if not exist ".venv\Scripts\python.exe" %PY% -m venv .venv
if errorlevel 1 goto failed

echo [2/4] Cai thu vien (lan dau can mang)
".venv\Scripts\python.exe" -m pip install --quiet --disable-pip-version-check -r requirements.txt
if errorlevel 1 goto failed

echo [3/4] Chay kiem thu
".venv\Scripts\python.exe" -m unittest discover -s tests
if errorlevel 1 goto failed

echo [4/4] Dong goi QuanLyTV.exe
".venv\Scripts\python.exe" -m PyInstaller --onefile --noconsole --noconfirm --log-level WARN --name QuanLyTV --distpath dist --workpath build --specpath build --paths src --add-data "%~dp0src\ui;ui" --add-data "%~dp0src\helper\info.dex;helper" --add-data "%~dp0themes;themes" src\app.py
if errorlevel 1 goto locked

echo.
echo XONG: %~dp0dist\QuanLyTV.exe
if /i not "%~1"=="nopause" pause
exit /b 0

:locked
echo [LOI] Khong dong goi duoc. Neu QuanLyTV.exe dang mo, hay dong lai roi chay lai.
:failed
echo BUILD THAT BAI
if /i not "%~1"=="nopause" pause
exit /b 1
