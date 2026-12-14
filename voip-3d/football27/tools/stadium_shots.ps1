# Renders a set of inspection captures of one stadium / atmosphere:
#   .\tools\stadium_shots.ps1 -Stadium english -Time day -Weather clear [-Shots wide,aerial,pitch,outside,broadcast]
param(
	[string]$Stadium = "english",
	[string]$Time = "day",
	[string]$Weather = "clear",
	[string]$Shots = "broadcast,wide,pitch,aerial,outside",
	[int]$Frames = 200
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$views = @{
	"broadcast" = @("--cam=broadcast")
	"wide"      = @("--cam-pos=-62,30,62", "--cam-look=8,6,-30", "--cam-fov=55")
	"pitch"     = @("--cam-pos=-6,1.6,36.4", "--cam-look=4,7,-60", "--cam-fov=62")
	"aerial"    = @("--cam=aerial")
	"outside"   = @("--cam-pos=-210,150,240", "--cam-look=0,5,0", "--cam-fov=42")
	"stand"     = @("--cam-pos=30,3,-20", "--cam-look=-10,12,-70", "--cam-fov=60")
}
foreach ($s in $Shots.Split(",")) {
	$out = "tests/output/st_${Stadium}_${Time}_${Weather}_$s.png"
	$args = @("--scene=match", "--stadium=$Stadium", "--time=$Time", "--weather=$Weather", "--no-hud", "--capture=$out", "--capture-frames=$Frames") + $views[$s]
	& "$PSScriptRoot\run_godot.ps1" -Timeout 150 -- -- @args 2>&1 | Select-String "SCRIPT ERROR|saved" | ForEach-Object { $_.Line }
}
