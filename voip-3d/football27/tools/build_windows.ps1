# Builds a runnable Windows copy of FOOTBALL 27 in build\FOOTBALL27\ without
# export templates: the project is exported as a .pck and placed next to a copy
# of the official Godot 4.7.2 runtime renamed FOOTBALL27.exe (Godot runs the
# .pck with the same base name automatically). Then smoke-tests the build
# off-screen and silently (a short AI-vs-AI match).
#   tools\build_windows.ps1            # build + smoke test
#   tools\build_windows.ps1 -NoTest    # build only
#   tools\build_windows.ps1 -Zip       # also writes build\FOOTBALL27_windows.zip
param([switch]$NoTest, [switch]$Zip)
. "$PSScriptRoot\godot.ps1"
$root = Split-Path $PSScriptRoot -Parent
$dist = Join-Path $root "build\FOOTBALL27"
New-Item -ItemType Directory -Force $dist | Out-Null
Remove-Item (Join-Path $dist "*") -Recurse -Force -ErrorAction SilentlyContinue

Write-Host "== exporting FOOTBALL27.pck" -ForegroundColor Cyan
& "$PSScriptRoot\run_godot.ps1" -Timeout 900 -- --headless --export-pack Windows build/FOOTBALL27/FOOTBALL27.pck |
    Select-String 'ERROR|SCRIPT ERROR' | ForEach-Object { $_.Line } | Out-Host
$pck = Join-Path $dist "FOOTBALL27.pck"
if (-not (Test-Path $pck)) { Write-Host "export failed" -ForegroundColor Red; exit 1 }

# The windowed runtime (not the _console one) so no console window opens.
$runtime = $Godot -replace '_console\.exe$', '.exe'
Copy-Item $runtime (Join-Path $dist "FOOTBALL27.exe")
Copy-Item (Join-Path $root "LICENSE*") $dist -ErrorAction SilentlyContinue
foreach ($doc in "PLAYING.md", "ASSET_MANIFEST.md") { Copy-Item (Join-Path $root $doc) $dist -ErrorAction SilentlyContinue }
# Godot's MIT licence and third-party notices, written by the engine itself.
& "$PSScriptRoot\run_godot.ps1" -Timeout 120 -- --headless -s res://football27/tools/write_licenses.gd -- --out=build/FOOTBALL27/GODOT_LICENSE.txt |
    Select-String 'LICENSES WRITTEN|SCRIPT ERROR' | ForEach-Object { $_.Line } | Out-Host
$mb = [math]::Round(((Get-ChildItem $dist -Recurse | Measure-Object Length -Sum).Sum) / 1MB, 1)
Write-Host "build: $dist ($mb MB)"

if (-not $NoTest) {
    Write-Host "== smoke test (off-screen, silent)" -ForegroundColor Cyan
    # An exported game reads override.cfg next to its executable: start as an
    # 8x8 unfocusable speck that the game then parks off-screen.
    $override = Join-Path $dist "override.cfg"
    Set-Content -Path $override -Encoding ascii -Value @(
        '[display]', 'window/size/window_width_override=8', 'window/size/window_height_override=8',
        'window/size/borderless=true', 'window/size/initial_position_type=0',
        'window/size/initial_position=Vector2i(0, 0)', 'window/size/no_focus=true')
    $out = Join-Path $env:TEMP "f27_build_out.txt"
    $p = Start-Process -FilePath (Join-Path $dist "FOOTBALL27.exe") -WorkingDirectory $dist -PassThru -NoNewWindow `
        -ArgumentList @('--audio-driver', 'Dummy', '--', '--scene=match', '--bot', '--quiet', '--half-seconds=20', '--quit-frames=2400', '--background') `
        -RedirectStandardOutput $out -RedirectStandardError "$out.err"
    $null = $p.Handle
    if (-not $p.WaitForExit(240000)) { $p.Kill(); Write-Host "smoke test TIMEOUT" -ForegroundColor Red }
    Remove-Item $override -ErrorAction SilentlyContinue
    $log = Get-Content $out, "$out.err" -ErrorAction SilentlyContinue
    Remove-Item $out, "$out.err" -ErrorAction SilentlyContinue
    $bad = $log | Select-String 'SCRIPT ERROR|Parse Error|Failed to load'
    $log | Select-String 'Godot Engine|Vulkan|quitting|SCRIPT ERROR' | ForEach-Object { $_.Line } | Out-Host
    if ($bad) { Write-Host "smoke test FAILED" -ForegroundColor Red; exit 1 }
    Write-Host "smoke test OK (exit $($p.ExitCode))" -ForegroundColor Green
}
if ($Zip) {
    $zipPath = Join-Path $root "build\FOOTBALL27_windows.zip"
    Remove-Item $zipPath -ErrorAction SilentlyContinue
    Compress-Archive -Path (Join-Path $dist "*") -DestinationPath $zipPath
    Write-Host "zip: $zipPath"
}
