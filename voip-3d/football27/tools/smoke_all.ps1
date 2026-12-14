# Soak-tests every drill headless with the AttackerBot and captures one
# rendered screenshot per scene. Fails on any SCRIPT ERROR or timeout.
$fail = 0
foreach ($d in 'free', 'shooting', '1v1', 'passing', 'dribbling', 'freekick', 'penalty') {
    Write-Host "== soak $d" -ForegroundColor Cyan
    $log = & "$PSScriptRoot\run_godot.ps1" -Timeout 300 -- --headless --fixed-fps 120 -- --scene=training --drill=$d --bot --quit-frames=9000
    if ($LASTEXITCODE -ne 0) { Write-Host "  exit code $LASTEXITCODE" -ForegroundColor Red; $fail++ }
    $errs = @($log | Select-String 'SCRIPT ERROR')
    if ($errs.Count) { $errs | Select-Object -First 5 | Out-Host; $fail++ }
    $log | Select-String 'EVENT' | ForEach-Object { ($_.Line -replace '\[EVENT t=\d+\] ', '') -replace ' by .*| power=.*', '' } |
        Group-Object | Sort-Object Count -Descending | ForEach-Object { "  {0,4}  {1}" -f $_.Count, $_.Name } | Out-Host
}
New-Item -ItemType Directory -Force "$PSScriptRoot\..\tests\output" | Out-Null
$shots = @(
    @('menu.png', @('--', '--capture=tests/output/menu.png', '--capture-frames=200')),
    @('free.png', @('--', '--scene=training', '--drill=free', '--bot', '--capture=tests/output/free.png', '--capture-frames=420')),
    @('shooting.png', @('--', '--scene=training', '--drill=shooting', '--bot', '--capture=tests/output/shooting.png', '--capture-frames=330')),
    @('1v1.png', @('--', '--scene=training', '--drill=1v1', '--bot', '--capture=tests/output/1v1.png', '--capture-frames=300'))
)
foreach ($s in $shots) {
    $log = & "$PSScriptRoot\run_godot.ps1" -Timeout 120 -- @($s[1])
    $ok = $log | Select-String 'saved .*\(OK\)'
    Write-Host ("== capture {0}: {1}" -f $s[0], $(if ($ok) { 'OK' } else { 'FAILED' }))
    if (-not $ok) { $fail++ }
}
exit $fail
