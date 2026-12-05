@echo off
rem Choose the AI for new local matches, including portal servers.
setlocal
set "ROOT=%~dp0"
if /i "%~1"=="rl" goto rl
if /i "%~1"=="script" goto script
if not "%~1"=="" (
	echo Kullanim: "%~nx0" [script^|rl]
	exit /b 1
)
echo 1. Script AI
echo 2. RL
choice /c 12 /n /m "Secim: "
if errorlevel 2 goto rl
if errorlevel 1 goto script
exit /b 1

:rl
call "%ROOT%start-rl.bat"
exit /b %errorlevel%

:script
if "%GODOT_BIN%"=="" set "GODOT_BIN=%USERPROFILE%\OneDrive\Desktop\Godot_v4.7.2-stable_win64_console.exe"
if not exist "%GODOT_BIN%" (
	echo Godot bulunamadi: %GODOT_BIN%
	exit /b 1
)
set "AI_MODE_DIR=%APPDATA%\Godot\app_userdata\voip-3d"
if not exist "%AI_MODE_DIR%" mkdir "%AI_MODE_DIR%"
if not exist "%AI_MODE_DIR%" (
	echo Mac AI ayar klasoru olusturulamadi: %AI_MODE_DIR%
	exit /b 1
)
> "%AI_MODE_DIR%\match_ai_mode.txt" echo script
if errorlevel 1 (
	echo Mac AI ayari yazilamadi.
	exit /b 1
)
echo Yeni maclar Script AI ile baslayacak.
"%GODOT_BIN%" --path "%ROOT%voip-3d"
exit /b %errorlevel%
