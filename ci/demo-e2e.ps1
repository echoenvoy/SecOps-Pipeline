<#
.SYNOPSIS
    Phase 10 — Unified End-to-End DevSecOps Demonstration & Verification Orchestrator.
.DESCRIPTION
    Reproduces and measures both halves of the SecOps-Pipeline lifecycle:
      1. Shift-Left Half:
         - Semgrep SAST Before/After gate (ci/verify-sast-gates.ps1)
         - Optional SonarQube Quality Gate Before/After (-IncludeSonarQube)
         - Hardened Docker build/push + Kubernetes rollout & /health probe
      2. Shift-Right Half:
         - Live runtime attack simulation -> Wazuh rules 100102, 100111, 100120
         - Log centralization, OpenSearch dashboard aggregations & latency probe
         - Automated TheHive Alert-to-Case promotion & deduplication
    Saves measured timings and outcomes to gitignored reports/e2e-metrics.json.
#>

[CmdletBinding()]
param (
    [switch]$IncludeSonarQube = $false,
    [switch]$SkipShiftLeft = $false,
    [switch]$SkipShiftRight = $false,
    [string]$MetricsOut = "reports/e2e-metrics.json"
)

$ErrorActionPreference = "Stop"
$overallStart = Get-Date
$results = @()

function Invoke-StageCheck {
    param (
        [string]$Phase,
        [string]$Name,
        [scriptblock]$Action
    )
    Write-Host ""
    Write-Host "================================================================================" -ForegroundColor Cyan
    Write-Host ">>> [$Phase] $Name" -ForegroundColor Cyan
    Write-Host "================================================================================" -ForegroundColor Cyan
    $t0 = Get-Date
    $status = "PASS"
    $exitCode = 0
    try {
        & $Action
        if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) {
            $exitCode = $LASTEXITCODE
            $status = "FAIL"
        }
    } catch {
        Write-Host "[ERROR] $_" -ForegroundColor Red
        $status = "FAIL"
        $exitCode = 1
    }
    $dur = [Math]::Round(((Get-Date) - $t0).TotalSeconds, 2)
    $script:results += [PSCustomObject]@{
        Phase           = $Phase
        Check           = $Name
        Status          = $status
        DurationSeconds = $dur
        ExitCode        = $exitCode
    }
    if ($status -ne "PASS") {
        throw "Stage '$Name' failed (exit code $exitCode)."
    }
}

Write-Host "================================================================================" -ForegroundColor Magenta
Write-Host ">>> SECOPS-PIPELINE — END-TO-END DEVSECOPS VERIFICATION (SHIFT-LEFT + SHIFT-RIGHT)" -ForegroundColor Magenta
Write-Host "================================================================================" -ForegroundColor Magenta
Write-Host "Timestamp : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor Yellow
Write-Host "Workspace : $PWD" -ForegroundColor Yellow

# ------------------------------------------------------------------------------
# HALF 1: SHIFT-LEFT (SAST -> Optional SonarQube -> Build -> Kubernetes Deploy)
# ------------------------------------------------------------------------------
if (-not $SkipShiftLeft) {
    Invoke-StageCheck -Phase "Phase 3" -Name "Semgrep SAST Gate (Before / After)" -Action {
        & powershell -ExecutionPolicy Bypass -File "ci/verify-sast-gates.ps1"
    }

    if ($IncludeSonarQube) {
        Invoke-StageCheck -Phase "Phase 4" -Name "SonarQube Quality Gate (Before / After)" -Action {
            & powershell -ExecutionPolicy Bypass -File "ci/verify-quality-gates.ps1"
        }
    } else {
        Write-Host ""
        Write-Host "[SKIP] Phase 4 SonarQube live scan skipped (pass -IncludeSonarQube to enable)." -ForegroundColor DarkGray
    }

    Invoke-StageCheck -Phase "Phase 5" -Name "Hardened Docker Build & Push + K8s Rollout" -Action {
        & powershell -ExecutionPolicy Bypass -File "ci/simulate-pipeline.ps1" -RealBuild -RealDeploy
    }
}

# ------------------------------------------------------------------------------
# HALF 2: SHIFT-RIGHT (Wazuh Runtime -> ELK/OpenSearch -> TheHive Auto-Case)
# ------------------------------------------------------------------------------
if (-not $SkipShiftRight) {
    Invoke-StageCheck -Phase "Phase 6" -Name "Wazuh Runtime Attack Detection (Brute-Force, IDOR, FIM)" -Action {
        & powershell -ExecutionPolicy Bypass -File "monitoring/wazuh/simulate-attacks.ps1"
    }

    Invoke-StageCheck -Phase "Phase 7" -Name "ELK / OpenSearch SOC Dashboards & Latency Probe" -Action {
        & powershell -ExecutionPolicy Bypass -File "monitoring/elk/verify-elk-dashboards.ps1"
    }

    Invoke-StageCheck -Phase "Phase 8-9" -Name "TheHive Alert-to-Case Automation & Deduplication" -Action {
        & powershell -ExecutionPolicy Bypass -File "ir/thehive/connector/verify-automation.ps1"
    }
}

$totalDuration = [Math]::Round(((Get-Date) - $overallStart).TotalSeconds, 2)

# Save metrics JSON (gitignored)
if (-not (Test-Path "reports")) { New-Item -ItemType Directory -Path "reports" -Force | Out-Null }
$summary = [ordered]@{
    timestamp            = (Get-Date -Format "o")
    totalDurationSeconds = $totalDuration
    stages               = $results
}
$summary | ConvertTo-Json -Depth 4 | Set-Content -Path $MetricsOut -Encoding UTF8

Write-Host ""
Write-Host "================================================================================" -ForegroundColor Green
Write-Host "END-TO-END DEVSECOPS VERIFICATION SUMMARY (${totalDuration}s total)" -ForegroundColor Green
Write-Host "================================================================================" -ForegroundColor Green
$results | Format-Table -AutoSize
Write-Host "Metrics saved to: $MetricsOut (gitignored)" -ForegroundColor DarkGray
Write-Host "[SUCCESS] Complete Shift-Left -> Shift-Right lifecycle verified!" -ForegroundColor Green
