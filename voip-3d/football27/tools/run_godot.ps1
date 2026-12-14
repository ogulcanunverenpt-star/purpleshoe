# Runs Godot with a hard timeout and prints its combined output.
#   tools\run_godot.ps1 -Timeout 60 -- --headless -s res://football27/tests/run_tests.gd
#   tools\run_godot.ps1 -Timeout 60 -- --headless -- --scene=training --bot
# PowerShell consumes the first '--'; anything after a second '--' is passed to
# the game as user arguments (see scripts/autoload/debug_capture.gd).
# Exit code: Godot's exit code, or 124 on timeout.
# Automated runs are silent and out of the way: the dummy audio driver is used
# and windowed runs open far off-screen without taking focus. Set
# $env:F27_FOREGROUND = 1 to watch / hear a run.
param(
    [int]$Timeout = 120,
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$GodotArgs
)
. "$PSScriptRoot\godot.ps1"
$out = Join-Path $env:TEMP ("godot_out_{0}.txt" -f $PID)
$err = Join-Path $env:TEMP ("godot_err_{0}.txt" -f $PID)
$quiet = @()
$userArgs = @($GodotArgs)
if (-not $env:F27_FOREGROUND) {
    $quiet += @('--audio-driver', 'Dummy')
    # Game-level flag (after the user-argument separator): the game parks its
    # window off-screen, unfocusable, and keeps text-to-speech silent.
    if ($userArgs -contains '--') { $userArgs += '--background' } else { $userArgs += @('--', '--background') }
}
$argList = @('--path', ('"{0}"' -f $ProjectDir)) + $quiet + $userArgs
# Window created as an 8x8 borderless, unfocusable speck (Godot reads
# res://football27/override.cfg at start-up; it clamps positions onto the screen), then the
# game moves it off-screen and sizes it. Removed again when the run ends.
$override = Join-Path $ProjectDir 'override.cfg'
$madeOverride = $false
if (-not $env:F27_FOREGROUND -and -not (Test-Path $override)) {
    Set-Content -Path $override -Encoding ascii -Value @(
        '[display]',
        'window/size/window_width_override=8',
        'window/size/window_height_override=8',
        'window/size/borderless=true',
        'window/size/initial_position_type=0',
        'window/size/initial_position=Vector2i(0, 0)',
        'window/size/no_focus=true'
    )
    $madeOverride = $true
}
$p = Start-Process -FilePath $Godot -ArgumentList $argList -RedirectStandardOutput $out -RedirectStandardError $err -NoNewWindow -PassThru
# Reading Handle keeps it open so ExitCode is available after exit (otherwise
# PowerShell reports an empty exit code and failures look like success).
$null = $p.Handle
$code = 0
if (-not $p.WaitForExit($Timeout * 1000)) {
    $p.Kill()
    $code = 124
    Write-Output "[run_godot] TIMEOUT after $Timeout s"
} else {
    $p.WaitForExit()
    $code = $p.ExitCode
}
if ($madeOverride) { Remove-Item $override -ErrorAction SilentlyContinue }
Get-Content $out, $err -ErrorAction SilentlyContinue
Remove-Item $out, $err -ErrorAction SilentlyContinue
exit $code
