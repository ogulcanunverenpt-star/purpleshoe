# Imports the project if needed, then runs the headless unit-test suite.
# Fails if any test fails OR if Godot reported a SCRIPT ERROR anywhere.
. "$PSScriptRoot\godot.ps1"
if (-not (Test-Path "$ProjectDir\.godot\global_script_class_cache.cfg")) {
    & "$PSScriptRoot\run_godot.ps1" -Timeout 300 -- --headless --import | Out-Null
}
$log = & "$PSScriptRoot\run_godot.ps1" -Timeout 900 -- --headless -s res://football27/tests/run_tests.gd
$code = $LASTEXITCODE
$log | Where-Object { $_ -notmatch '^\s+(GDScript backtrace|\[\d+\] )' } | Out-Host
$scriptErrors = @($log | Select-String 'SCRIPT ERROR').Count
if ($scriptErrors -gt 0) { Write-Host "[run_tests] $scriptErrors SCRIPT ERROR line(s) detected" -ForegroundColor Red; if ($code -eq 0) { $code = 1 } }
exit $code
