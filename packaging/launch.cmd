@echo off
setlocal DisableDelayedExpansion
pushd "%~dp0" || exit /b 1
set "FLAGS="
if /I "%~1"=="--install-only" set "FLAGS=--install-only"
"Files\Engine\Godot_v4.8-stable_win64_console.exe" --headless --path "%CD%\Files\Project" --script "%CD%\Files\install.gd" -- %FLAGS%
set "RESULT=%ERRORLEVEL%"
popd
if not "%RESULT%"=="0" pause
exit /b %RESULT%
