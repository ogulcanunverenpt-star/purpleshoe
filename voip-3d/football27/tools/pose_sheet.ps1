# Renders one animation at several times in the player inspection screen and
# tiles the frames into a contact sheet (visual check of authored clips).
#   .\tools\pose_sheet.ps1 -Anim fb_kick -Times 0,0.24,0.4,0.58 -Yaw 90
param(
	[string]$Anim = "fb_kick",
	[double[]]$Times = @(0.0, 0.25, 0.5, 0.75),
	[int]$Yaw = 90,
	[string]$View = "body",
	[int]$Player = 7,
	[string]$Out = ""
)
$ErrorActionPreference = "Stop"
$root = Split-Path $PSScriptRoot -Parent
if ($Out -eq "") { $Out = "tests/output/sheet_$Anim.png" }
$frames = @()
$i = 0
foreach ($t in $Times) {
	$f = "tests/output/_sheet_$i.png"
	& "$PSScriptRoot\run_godot.ps1" -Timeout 120 -- -- --scene=inspect --inspect-player=$Player --inspect-view=$View `
		--inspect-yaw=$Yaw --inspect-anim=$Anim --inspect-time=$t --capture=$f --capture-frames=40 2>&1 |
		Select-String "SCRIPT ERROR" | ForEach-Object { Write-Host $_ }
	$frames += (Join-Path $root $f)
	$i++
}
$py = @"
import sys
from PIL import Image
fr = sys.argv[2:]
w, h = 420, 450
out = Image.new('RGB', (w * len(fr), h))
for i, p in enumerate(fr):
    im = Image.open(p).crop((500, 0, 1340, 900)).resize((w, h))
    out.paste(im, (i * w, 0))
out.save(sys.argv[1])
"@
$py | python - (Join-Path $root $Out) @frames
Write-Host "sheet: $Out"
