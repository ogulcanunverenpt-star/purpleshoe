# Reproducible 11v11 benchmark: AI vs AI, fixed seed, real rendered window
# (off-screen unless $env:F27_FOREGROUND=1), V-Sync off, each graphics preset.
# Results: tests/output/bench/<label>.json and a summary table.
param(
    [string]$Resolution = "1920x1080",
    [int]$Seconds = 60,
    [int]$Seed = 27,
    [string]$Presets = "0,1,2,3",
    [string]$Stadium = "english",
    [string]$Time = "night",
    [string]$Label = ""
)
$root = Split-Path $PSScriptRoot -Parent
$out = Join-Path $root "tests\output\bench"
New-Item -ItemType Directory -Force $out | Out-Null
$rows = @()
foreach ($q in $Presets.Split(",")) {
    $name = "{0}q{1}_{2}{3}" -f $Label, $q, $Resolution, $(if ($Label) { "" } else { "" })
    $json = "tests/output/bench/$name.json"
    Write-Host "== preset $q at $Resolution ($Seconds s)" -ForegroundColor Cyan
    $log = & "$PSScriptRoot\run_godot.ps1" -Timeout ($Seconds + 180) -- -- --scene=match --bot --seed=$Seed --half-seconds=600 `
        --stadium=$Stadium --time=$Time --window=$Resolution --quality=$q --vsync=0 --quiet --benchmark=$Seconds --bench-warmup=12 --bench-out=$json
    $log | Select-String '\[bench\] [^R]|SCRIPT ERROR' | ForEach-Object { $_.Line } | Out-Host
    $file = Join-Path $root $json
    if (Test-Path $file) { $rows += (Get-Content $file -Raw | ConvertFrom-Json) }
}
$rows | Select-Object resolution, quality, avg_fps, frame_ms_p50, frame_ms_p95, frame_ms_p99, low1_fps, frames_over_33ms, gpu_ms_mean, bottleneck, peak_working_set_mb, vram_mb_peak |
    Format-Table -AutoSize | Out-Host
