# Football database tool: generate | validate | export | import | revert (see DATABASE.md).
# Examples:
#   .\tools\db_tool.ps1 validate
#   .\tools\db_tool.ps1 export --out=C:/temp/f27_csv
#   .\tools\db_tool.ps1 import --in=C:/temp/f27_csv
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest)
& "$PSScriptRoot\run_godot.ps1" -Timeout 180 -- --headless -s res://football27/tools/db_tool.gd -- @Rest
exit $LASTEXITCODE
