@echo off
rem Start the trainer and the game. Run npm start separately in server\.
rem Override RL_TRAINER_PORT, RL_PYTHON or GODOT_BIN if needed.
setlocal
set "ROOT=%~dp0"
if "%RL_TRAINER_PORT%"=="" set "RL_TRAINER_PORT=7777"
if "%RL_PYTHON%"=="" set "RL_PYTHON=%ROOT%rl\env\Scripts\python.exe"
if "%GODOT_BIN%"=="" set "GODOT_BIN=%USERPROFILE%\OneDrive\Desktop\Godot_v4.7.2-stable_win64_console.exe"

if not exist "%RL_PYTHON%" (
	echo RL Python bulunamadi: %RL_PYTHON%
	exit /b 1
)
if not exist "%GODOT_BIN%" (
	echo Godot bulunamadi: %GODOT_BIN%
	exit /b 1
)
call :check_trainer
if %errorlevel% equ 2 exit /b 1
if %errorlevel% equ 1 (
	start "RL trainer" /D "%ROOT%" "%RL_PYTHON%" "%ROOT%rl\live.py" --host 127.0.0.1 --port %RL_TRAINER_PORT% --checkpoints "%ROOT%rl\checkpoints" --deterministic
	for /l %%i in (1,1,30) do (
		timeout /t 1 /nobreak >nul
		call :check_trainer
		if not errorlevel 1 goto trainer_ready
		if errorlevel 2 exit /b 1
	)
	echo RL trainer baslatilamadi; pencereyi kontrol edin.
	exit /b 1
)
:trainer_ready
set "AI_MODE_DIR=%APPDATA%\Godot\app_userdata\voip-3d"
if not exist "%AI_MODE_DIR%" mkdir "%AI_MODE_DIR%"
if not exist "%AI_MODE_DIR%" (
	echo Mac AI ayar klasoru olusturulamadi: %AI_MODE_DIR%
	exit /b 1
)
> "%AI_MODE_DIR%\match_ai_mode.txt" echo rl
if errorlevel 1 (
	echo Mac AI ayari yazilamadi.
	exit /b 1
)
echo RL trainer hazir: 127.0.0.1:%RL_TRAINER_PORT%
"%GODOT_BIN%" --path "%ROOT%voip-3d"
exit /b %errorlevel%

:check_trainer
powershell -NoProfile -Command "$c = Get-NetTCPConnection -LocalPort ([int]$env:RL_TRAINER_PORT) -State Listen -ErrorAction SilentlyContinue; if (!$c) { exit 1 }; $p = Get-CimInstance Win32_Process -Filter ('ProcessId = ' + $c[0].OwningProcess); if ($p.CommandLine -and $p.CommandLine.IndexOf(($env:ROOT + 'rl\live.py'), [StringComparison]::OrdinalIgnoreCase) -ge 0) { exit 0 }; Write-Host ('RL portu baska bir uygulama tarafindan kullaniliyor: ' + $env:RL_TRAINER_PORT); exit 2"
exit /b %errorlevel%
