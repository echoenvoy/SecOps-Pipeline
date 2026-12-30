<#
.SYNOPSIS
    Runs the Phase 9 Alert-to-Case connector in single-shot (--once) or daemon mode.
#>
[CmdletBinding()]
param (
    [switch]$Daemon = $false,
    [int]$IntervalSeconds = 15
)

if ($Daemon) {
    & python ir/thehive/connector/alert_to_case.py --daemon --interval $IntervalSeconds
} else {
    & python ir/thehive/connector/alert_to_case.py --once
}
exit $LASTEXITCODE
