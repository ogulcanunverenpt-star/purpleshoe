# Locates the Godot 4 console executable. Override with $env:GODOT.
$candidates = @(@(
    $env:GODOT,
    "$env:LOCALAPPDATA\Programs\Godot\Godot_v4.7.2-stable_win64_console.exe"
) | Where-Object { $_ -and (Test-Path $_) })
if (-not $candidates) { throw "Godot 4 not found. Set `$env:GODOT to Godot_v4.x_win64_console.exe" }
$script:Godot = $candidates[0]
$script:ProjectDir = Split-Path -Parent $PSScriptRoot
