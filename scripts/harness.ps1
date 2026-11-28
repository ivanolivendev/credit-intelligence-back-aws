param([Parameter(Mandatory = $true)][string]$Command)
$ErrorActionPreference = 'Stop'
& py -3 "$PSScriptRoot/harness.py" $Command
exit $LASTEXITCODE
