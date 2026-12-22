param([int]$Build = 3013, [string]$Tag = 'after')
$ErrorActionPreference = 'Continue'
Set-Location (Split-Path -Parent $PSScriptRoot)
& "$PSScriptRoot\build_perf.ps1" -Build $Build -Extra XC_NOGOV=true | Out-Null
& "$PSScriptRoot\perf_matrix.ps1" -Scenarios tool\scenarios\levels.txt -Tag "$Tag-levels" | Out-Null
& "$PSScriptRoot\perf_matrix.ps1" -Scenarios tool\scenarios\matrix.txt -Tag $Tag -NoLaunch:$false | Out-Null
